'use strict';

const {FieldValue} = require('firebase-admin/firestore');

/**
 * The notification tokens of a user document, each once.
 * @param {object|undefined|null} data The user document's data.
 * @return {string[]} fcmToken and every entry of fcmTokens.
 */
function tokensOf(data) {
  const tokens = new Set();
  if (data && typeof data.fcmToken === 'string' && data.fcmToken) {
    tokens.add(data.fcmToken);
  }
  if (data && Array.isArray(data.fcmTokens)) {
    for (const token of data.fcmTokens) {
      if (typeof token === 'string' && token) tokens.add(token);
    }
  }
  return [...tokens];
}

/**
 * The tokens of a user document that get chat notifications: tokensOf
 * without the devices where chat notifications are muted
 * (chatMutedFcmTokens).
 * @param {object|undefined|null} data The user document's data.
 * @return {string[]} Tokens to notify about chat messages and reactions.
 */
function chatTokensOf(data) {
  const muted = data && Array.isArray(data.chatMutedFcmTokens) ?
      data.chatMutedFcmTokens : [];
  return tokensOf(data).filter((token) => !muted.includes(token));
}

/**
 * The update that removes [tokens] from a user document, or null when the
 * document holds none of them.
 * @param {object|undefined|null} data The user document's data.
 * @param {string[]} tokens Tokens to remove.
 * @return {object|null} Fields for update().
 */
function tokenRemovalUpdate(data, tokens) {
  if (!data) return null;
  const update = {};
  if (tokens.includes(data.fcmToken)) update.fcmToken = FieldValue.delete();
  for (const field of ['fcmTokens', 'chatMutedFcmTokens']) {
    if (Array.isArray(data[field]) &&
        data[field].some((token) => tokens.includes(token))) {
      update[field] = FieldValue.arrayRemove(...tokens);
    }
  }
  return Object.keys(update).length > 0 ? update : null;
}

module.exports = {
  tokensOf,
  chatTokensOf,
  tokenRemovalUpdate,
};
