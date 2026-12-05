import {spawnSync} from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const dir = path.dirname(fileURLToPath(import.meta.url));
const captureFile = path.join(dir, 'fcm_capture.jsonl');
const capturePreload = path.join(dir, 'fcm_capture.cjs');
const firebaseCli =
    path.join(dir, 'node_modules', 'firebase-tools', 'lib', 'bin',
        'firebase.js');

const allTests = [
  'busy_slots.test.mjs',
  'fcm_token.test.mjs',
  'chat_notifications.test.mjs',
  'chat_load_test.test.mjs',
];
const tests = process.argv.length > 2 ? process.argv.slice(2) : allTests;

fs.rmSync(captureFile, {force: true});

const result = spawnSync(process.execPath, [
  firebaseCli,
  'emulators:exec',
  '--only', 'firestore,functions,storage,auth',
  '--project', 'demo-ngy',
  tests.map((file) => `node ${file}`).join(' && '),
], {
  cwd: dir,
  stdio: 'inherit',
  env: {
    ...process.env,
    FCM_CAPTURE_FILE: captureFile,
    NODE_OPTIONS: [
      process.env.NODE_OPTIONS,
      `--require ${JSON.stringify(capturePreload)}`,
    ].filter(Boolean).join(' '),
  },
});

process.exit(result.status ?? 1);
