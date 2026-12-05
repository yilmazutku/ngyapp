'use strict';

const fs = require('fs');

const captureFile = process.env.FCM_CAPTURE_FILE;
const deadTokenPrefix = 'olu-';

function loadMessaging() {
  try {
    return require(require.resolve('firebase-admin/messaging', {
      paths: [process.cwd()],
    }));
  } catch (e) {
    return null;
  }
}

const messaging = captureFile ? loadMessaging() : null;

if (messaging) {
  messaging.Messaging.prototype.sendEachForMulticast = async function(message) {
    fs.appendFileSync(captureFile, `${JSON.stringify(message)}\n`);
    const responses = message.tokens.map((token) => token.startsWith(
        deadTokenPrefix) ? {
      success: false,
      error: {code: 'messaging/registration-token-not-registered'},
    } : {success: true, messageId: `capture-${token}`});
    const successCount = responses.filter((r) => r.success).length;
    return {
      responses,
      successCount,
      failureCount: responses.length - successCount,
    };
  };
}
