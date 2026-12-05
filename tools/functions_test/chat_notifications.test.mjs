import fs from 'node:fs';
import admin from 'firebase-admin';

const PROJECT = 'demo-ngy';
const CAPTURE = process.env.FCM_CAPTURE_FILE;
const NILAY = '0MvvbZsjbmNPW4QYShRNSOOtkE43';
const ADMIN2 = 'SdPI69ChOvepuq9HrlW6no9rMRn1';
const CLIENT = 'sessiz-cihaz-danisan';

if (!CAPTURE) {
  console.error('FCM_CAPTURE_FILE yok: testleri "npm test" ile çalıştırın.');
  process.exit(1);
}

admin.initializeApp({projectId: PROJECT});
const db = admin.firestore();
const {FieldValue, Timestamp} = admin.firestore;

let failures = 0;
function check(name, ok, detail = '') {
  console.log(`${ok ? 'OK  ' : 'FAIL'} ${name}${detail ? ` | ${detail}` : ''}`);
  if (!ok) failures++;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const users = db.collection('users');
const messages = (chatId) =>
  db.collection('chats').doc(chatId).collection('messages');

function captured() {
  if (!fs.existsSync(CAPTURE)) return [];
  return fs.readFileSync(CAPTURE, 'utf8').split('\n').filter(Boolean)
      .map((line) => JSON.parse(line));
}

async function waitSend(predicate, timeoutMs = 60000) {
  const end = Date.now() + timeoutMs;
  do {
    const found = captured().find(predicate);
    if (found) return found;
    await sleep(300);
  } while (Date.now() < end);
  return null;
}

async function waitUser(uid, predicate, timeoutMs = 30000) {
  const end = Date.now() + timeoutMs;
  let snap;
  do {
    snap = await users.doc(uid).get();
    if (predicate(snap)) return snap;
    await sleep(300);
  } while (Date.now() < end);
  return snap;
}

const byBody = (body) => (m) => m.notification && m.notification.body === body;
const sameSet = (a, b) =>
  JSON.stringify([...(a || [])].sort()) === JSON.stringify([...b].sort());
const tokensOf = (m) => JSON.stringify(m ? m.tokens : null);
const listOf = (snap, field) => snap.get(field) || [];

async function send(chatId, senderId, text) {
  return messages(chatId).add({
    chatId, senderId, text, createdAt: Timestamp.now(),
  });
}

async function expectNothingSentFor(body, controlBody) {
  await waitSend(byBody(controlBody));
  await sleep(3000);
  return !captured().some(byBody(body));
}

await users.doc(NILAY).set({
  name: 'Nilay', fcmToken: 'nilay-mac', fcmTokens: ['nilay-tel', 'nilay-mac'],
  chatMutedFcmTokens: ['nilay-mac'],
});
await users.doc(ADMIN2).set({
  name: 'Admin', fcmToken: 'admin-tel', chatMutedFcmTokens: ['admin-tel'],
});
await users.doc(CLIENT).set({
  name: 'Ayşe', surname: 'Kaya', fcmToken: 'danisan-tel',
});
await sleep(3000);

const clientMessage = await send(CLIENT, CLIENT, 'C1 danışan mesajı');
let sent = await waitSend(byBody('C1 danışan mesajı'));
check('C1 danışan mesajı Nilay\'ın sessize almadığı telefona gider, ' +
    'son girdiği cihaz olsa da MacBook\'a gitmez',
sameSet(sent && sent.tokens, ['nilay-tel']), tokensOf(sent));
check('C1b bildirim ofise gider, başlıkta danışanın adı var',
    !!sent && sent.data.type === 'chat_admin' &&
    sent.data.chatId === CLIENT && sent.notification.title === 'Ayşe Kaya',
    JSON.stringify(sent && sent.data));

const officeMessage = await send(CLIENT, NILAY, 'C2 ofis mesajı');
sent = await waitSend(byBody('C2 ofis mesajı'));
check('C2 ofisin mesajı danışana gider (danışan etkilenmez)',
    !!sent && sent.data.type === 'chat' &&
    sameSet(sent.tokens, ['danisan-tel']), tokensOf(sent));

await officeMessage.update({[`reactions.${CLIENT}`]: '👍'});
sent = await waitSend((m) => m.data && m.data.type === 'chat_admin' &&
    m.data.messageId === officeMessage.id);
check('C3 danışanın ifadesi Nilay\'ın sessize almadığı telefona gider',
    sameSet(sent && sent.tokens, ['nilay-tel']), tokensOf(sent));

await clientMessage.update({[`reactions.${NILAY}`]: '❤️'});
sent = await waitSend((m) => m.data && m.data.type === 'chat' &&
    m.data.messageId === clientMessage.id);
check('C4 ofisin ifadesi danışana gider (danışan etkilenmez)',
    sameSet(sent && sent.tokens, ['danisan-tel']), tokensOf(sent));

const adminOwnMessage = await send(ADMIN2, ADMIN2, 'C5 admin kendi sohbetinde');
sent = await waitSend(byBody('C5 admin kendi sohbetinde'));
check('C5 danışan gibi yazışan adminin mesajı ofise gider',
    !!sent && sent.data.type === 'chat_admin' &&
    sameSet(sent.tokens, ['nilay-tel']), tokensOf(sent));

await send(ADMIN2, NILAY, 'C6 sessiz admine mesaj');
await adminOwnMessage.update({[`reactions.${NILAY}`]: '👍'});
await send(CLIENT, NILAY, 'C6 kontrol');
check('C6 bütün cihazlarını sessize alan hesaba ofisin mesajı gönderilmez',
    await expectNothingSentFor('C6 sessiz admine mesaj', 'C6 kontrol'));
check('C6b ofisin ifadesi de gönderilmez',
    !captured().some((m) => m.data && m.data.type === 'chat' &&
        m.data.messageId === adminOwnMessage.id));

await users.doc(ADMIN2).update({
  chatMutedFcmTokens: FieldValue.arrayRemove('admin-tel'),
});
await send(ADMIN2, NILAY, 'C7 sesi açılan admine mesaj');
sent = await waitSend(byBody('C7 sesi açılan admine mesaj'));
check('C7 cihazında sesi yeniden açılınca bildirim yine gider',
    sameSet(sent && sent.tokens, ['admin-tel']), tokensOf(sent));

await users.doc(NILAY).update({
  chatMutedFcmTokens: FieldValue.arrayRemove('nilay-mac'),
});
await send(CLIENT, CLIENT, 'C8 iki cihaz');
sent = await waitSend(byBody('C8 iki cihaz'));
check('C8 MacBook\'ta da açılınca iki cihaza gider',
    sameSet(sent && sent.tokens, ['nilay-tel', 'nilay-mac']), tokensOf(sent));

await users.doc(NILAY).update({
  chatMutedFcmTokens: FieldValue.arrayUnion('nilay-tel', 'nilay-mac'),
});
await send(CLIENT, CLIENT, 'C9 hepsi sessiz');
await send(CLIENT, NILAY, 'C9 kontrol');
check('C9 Nilay bütün cihazlarında kapatınca hiç gönderim yapılmaz',
    await expectNothingSentFor('C9 hepsi sessiz', 'C9 kontrol'));

await db.collection('news').doc('sessiz-cihaz-duyuru').set({
  title: 'C10 duyuru', bodyText: 'C10 duyuru metni', isPublished: true,
});
sent = await waitSend((m) => m.data && m.data.type === 'news' &&
    m.data.newsId === 'sessiz-cihaz-duyuru');
check('C10 duyuru, sohbeti sessize alınmış cihazlara da gider',
    !!sent && ['nilay-tel', 'nilay-mac', 'admin-tel', 'danisan-tel']
        .every((token) => sent.tokens.includes(token)), tokensOf(sent));

await users.doc(NILAY).update({
  fcmTokens: FieldValue.arrayUnion('olu-ipad'),
  chatMutedFcmTokens: FieldValue.arrayUnion('olu-ipad'),
});
await sleep(3000);
await db.collection('news').doc('sessiz-cihaz-duyuru-2').set({
  title: 'C11 duyuru', bodyText: 'C11 duyuru metni', isPublished: true,
});
const nilay = await waitUser(NILAY, (s) =>
  !listOf(s, 'fcmTokens').includes('olu-ipad') &&
    !listOf(s, 'chatMutedFcmTokens').includes('olu-ipad'));
check('C11 artık geçersiz olan sessiz cihaz iki listeden de silinir',
    !listOf(nilay, 'fcmTokens').includes('olu-ipad') &&
    !listOf(nilay, 'chatMutedFcmTokens').includes('olu-ipad'),
    JSON.stringify(nilay.data()));
check('C11b Nilay\'ın diğer cihazları ve tercihleri kalır',
    sameSet(listOf(nilay, 'fcmTokens'), ['nilay-tel', 'nilay-mac']) &&
    sameSet(listOf(nilay, 'chatMutedFcmTokens'), ['nilay-tel', 'nilay-mac']),
    JSON.stringify(nilay.data()));

if (failures > 0) {
  console.error(`\n${failures} beklenti karşılanmadı`);
  process.exit(1);
}
console.log('\nTüm beklentiler karşılandı');
process.exit(0);
