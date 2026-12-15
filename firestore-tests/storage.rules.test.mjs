// Storage security rules tests (garment photos). They run against the real
// Storage emulator, loading ../storage.rules:
//
//   cd firestore-tests && npm ci && npm test
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  deleteObject,
  getBytes,
  getDownloadURL,
  getMetadata,
  listAll,
  ref,
  uploadBytes,
} from 'firebase/storage';

const PROJECT_ID = 'demo-smartclothes';
let env;

const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]);
const path = (uid, item = 'item_1') => `users/${uid}/wardrobe/${item}/photo`;
const alice = () => env.authenticatedContext('alice').storage();
const bob = () => env.authenticatedContext('bob').storage();
const anon = () => env.unauthenticatedContext().storage();
const put = (storage, p, data = PNG, contentType = 'image/png') =>
  uploadBytes(ref(storage, p), data, { contentType });

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    storage: {
      rules: readFileSync(new URL('../storage.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearStorage();
  await env.withSecurityRulesDisabled(async (context) => {
    await uploadBytes(ref(context.storage(), path('alice')), PNG, {
      contentType: 'image/png',
    });
  });
});

describe('garment photos: owner only', () => {
  test('the owner can upload, read and delete', async () => {
    await assertSucceeds(put(alice(), path('alice', 'item_2')));
    const bytes = await assertSucceeds(getBytes(ref(alice(), path('alice'))));
    assert.equal(bytes.byteLength, PNG.byteLength);
    await assertSucceeds(getMetadata(ref(alice(), path('alice'))));
    await assertSucceeds(deleteObject(ref(alice(), path('alice', 'item_2'))));
  });

  test('another user cannot read, overwrite or delete', async () => {
    await assertFails(getBytes(ref(bob(), path('alice'))));
    await assertFails(getMetadata(ref(bob(), path('alice'))));
    await assertFails(getDownloadURL(ref(bob(), path('alice'))));
    await assertFails(put(bob(), path('alice')));
    await assertFails(deleteObject(ref(bob(), path('alice'))));
  });

  test('signed-out users have no access', async () => {
    await assertFails(getBytes(ref(anon(), path('alice'))));
    await assertFails(put(anon(), path('alice', 'item_3')));
    await assertFails(deleteObject(ref(anon(), path('alice'))));
  });

  test('no listing, even of your own folder', async () => {
    await assertFails(listAll(ref(alice(), 'users/alice/wardrobe')));
    await assertFails(listAll(ref(bob(), 'users/alice')));
  });

  test('only images up to 8 MiB at the exact photo path', async () => {
    await assertFails(put(alice(), path('alice', 'item_4'), PNG, 'text/html'));
    await assertFails(
      put(alice(), path('alice', 'item_4'), PNG, 'application/octet-stream'),
    );
    await assertFails(put(alice(), path('alice', 'item_4'), new Uint8Array()));
    await assertFails(
      put(alice(), path('alice', 'item_4'), new Uint8Array(8 * 1024 * 1024 + 1)),
    );
    await assertSucceeds(
      put(alice(), path('alice', 'item_4'), new Uint8Array(1024), 'image/jpeg'),
    );
    await assertSucceeds(
      put(alice(), path('alice', 'item_5'), PNG, 'image/webp'),
    );
    // Other names or folders are closed, also for the owner.
    await assertFails(put(alice(), 'users/alice/wardrobe/item_4/original'));
    await assertFails(put(alice(), 'users/alice/avatar.png'));
    await assertFails(put(alice(), 'public/photo.png'));
  });
});
