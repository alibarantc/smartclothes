// Firestore security rules tests. They run against the real Firestore
// emulator (not a fake), loading ../firestore.rules:
//
//   cd firestore-tests && npm ci && npm test
//
// `npm test` starts the emulator through the Firebase CLI (needs Java).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  runTransaction,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  collection,
  limit as queryLimit,
  orderBy,
  query,
  where,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

const PROJECT_ID = 'demo-smartclothes';
let env;

const now = 1765600000000;

function garment(ownerId, id, category) {
  return {
    id,
    ownerId,
    name: id,
    category,
    color: 'siyah',
    seasons: [],
    occasions: [],
    brand: null,
    notes: null,
    photoPath: null,
    isFavorite: false,
    laundryStatus: 'clean',
    createdAt: now,
    updatedAt: now,
  };
}

function fingerprintOf(ids) {
  return [...new Set(ids)].sort().join('.');
}

function outfit(ownerId, id, ids, extra = {}) {
  return {
    id,
    ownerId,
    name: 'Kombin',
    clothingItemIds: ids,
    fingerprint: fingerprintOf(ids),
    isFavorite: false,
    source: 'manual',
    notes: null,
    occasion: null,
    season: null,
    createdAt: now,
    updatedAt: now,
    ...extra,
  };
}

const keyId = (fingerprint) => `fp-${fingerprint}`;
const outfitRef = (db, uid, id) => doc(db, `users/${uid}/savedOutfits/${id}`);
const keyRef = (db, uid, fingerprint) =>
  doc(db, `users/${uid}/savedOutfitKeys/${keyId(fingerprint)}`);

/** Writes an outfit together with its uniqueness key, like the app does. */
function createWithKey(db, uid, data) {
  const batch = writeBatch(db);
  batch.set(outfitRef(db, uid, data.id), data);
  batch.set(keyRef(db, uid, data.fingerprint), { outfitId: data.id });
  return batch.commit();
}

const alice = () => env.authenticatedContext('alice').firestore();
const bob = () => env.authenticatedContext('bob').firestore();
const anon = () => env.unauthenticatedContext().firestore();

const BASE = ['top1', 'bottom1', 'shoe1'];

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const items = [
      garment('alice', 'top1', 'tops'),
      garment('alice', 'top2', 'tops'),
      garment('alice', 'bottom1', 'bottoms'),
      garment('alice', 'shoe1', 'shoes'),
      garment('alice', 'dress1', 'dresses'),
      garment('alice', 'coat1', 'outerwear'),
      garment('alice', 'acc1', 'accessories'),
      garment('alice', 'acc2', 'accessories'),
      garment('alice', 'acc3', 'accessories'),
      garment('alice', 'acc4', 'accessories'),
      garment('bob', 'bobtop', 'tops'),
    ];
    for (const item of items) {
      await setDoc(doc(db, `users/${item.ownerId}/wardrobeItems/${item.id}`), item);
    }
  });
});

/** Seeds a valid saved outfit for alice without going through the rules. */
async function seedAliceOutfit(id = 'o1', ids = BASE) {
  const data = outfit('alice', id, ids);
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(outfitRef(db, 'alice', id), data);
    await setDoc(keyRef(db, 'alice', data.fingerprint), { outfitId: id });
  });
  return data;
}

describe('authentication and isolation', () => {
  test('signed-out users can neither read nor write', async () => {
    await seedAliceOutfit();
    const db = anon();
    await assertFails(getDoc(outfitRef(db, 'alice', 'o1')));
    await assertFails(getDocs(collection(db, 'users/alice/savedOutfits')));
    await assertFails(createWithKey(db, 'alice', outfit('alice', 'o2', ['dress1', 'shoe1'])));
  });

  test('another user cannot read, change or delete the outfit', async () => {
    const data = await seedAliceOutfit();
    const db = bob();
    await assertFails(getDoc(outfitRef(db, 'alice', 'o1')));
    await assertFails(getDocs(collection(db, 'users/alice/savedOutfits')));
    await assertFails(getDoc(keyRef(db, 'alice', data.fingerprint)));
    await assertFails(updateDoc(outfitRef(db, 'alice', 'o1'), { isFavorite: true }));
    await assertFails(deleteDoc(outfitRef(db, 'alice', 'o1')));
  });

  test('a user cannot create an outfit in someone else\'s collection', async () => {
    await assertFails(createWithKey(bob(), 'alice', outfit('alice', 'o9', BASE)));
    await assertFails(createWithKey(bob(), 'alice', outfit('bob', 'o9', BASE)));
  });

  test('wardrobe items stay owner-only', async () => {
    await assertFails(getDoc(doc(bob(), 'users/alice/wardrobeItems/top1')));
    await assertSucceeds(getDoc(doc(alice(), 'users/alice/wardrobeItems/top1')));
    await assertSucceeds(
      setDoc(doc(alice(), 'users/alice/wardrobeItems/new1'), garment('alice', 'new1', 'tops')),
    );
  });
});

describe('creating saved outfits', () => {
  test('the owner can create a valid outfit with its key', async () => {
    const db = alice();
    await assertSucceeds(createWithKey(db, 'alice', outfit('alice', 'o1', BASE, {
      name: 'Hafta içi', notes: 'Toplantı günü', isFavorite: true, source: 'recommended',
      occasion: 'work', season: 'autumn',
    })));
    await assertSucceeds(getDoc(outfitRef(db, 'alice', 'o1')));
  });

  test('dress + shoes (2 pieces) and 8 pieces are accepted', async () => {
    const db = alice();
    await assertSucceeds(createWithKey(db, 'alice', outfit('alice', 'd1', ['dress1', 'shoe1'])));
    const eight = ['top1', 'bottom1', 'shoe1', 'coat1', 'acc1', 'acc2', 'acc3', 'acc4'];
    await assertSucceeds(createWithKey(db, 'alice', outfit('alice', 'big', eight)));
  });

  test('an outfit without its key document is rejected', async () => {
    await assertFails(setDoc(outfitRef(alice(), 'alice', 'o1'), outfit('alice', 'o1', BASE)));
  });

  test('garments that are not in the owner\'s wardrobe are rejected', async () => {
    const db = alice();
    await assertFails(createWithKey(db, 'alice', outfit('alice', 'o1', ['bobtop', 'bottom1', 'shoe1'])));
    await assertFails(createWithKey(db, 'alice', outfit('alice', 'o2', ['ghost', 'bottom1', 'shoe1'])));
  });

  test('the same garments in another order are a duplicate', async () => {
    await seedAliceOutfit('o1', BASE);
    const reordered = outfit('alice', 'o2', ['shoe1', 'top1', 'bottom1']);
    // The key already exists, so writing it again is an update: denied.
    await assertFails(createWithKey(alice(), 'alice', reordered));
  });

  test('invalid data is rejected', async () => {
    const db = alice();
    const cases = {
      'empty name': outfit('alice', 'x1', BASE, { name: '   ' }),
      'name over 60': outfit('alice', 'x2', BASE, { name: 'a'.repeat(61) }),
      'notes over 500': outfit('alice', 'x3', BASE, { notes: 'a'.repeat(501) }),
      'single piece': outfit('alice', 'x4', ['dress1']),
      'empty outfit': { ...outfit('alice', 'x5', BASE), clothingItemIds: [], fingerprint: '' },
      'repeated garment': {
        ...outfit('alice', 'x6', BASE),
        clothingItemIds: ['top1', 'top1', 'shoe1'],
        fingerprint: 'shoe1.top1.top1',
      },
      'unsorted fingerprint': { ...outfit('alice', 'x7', BASE), fingerprint: 'top1.bottom1.shoe1' },
      'fingerprint of other garments': { ...outfit('alice', 'x8', BASE), fingerprint: 'dress1.shoe1' },
      'unknown field': outfit('alice', 'x9', BASE, { hacked: true }),
      'non-bool favourite': outfit('alice', 'x10', BASE, { isFavorite: 'yes' }),
      'unknown source': outfit('alice', 'x11', BASE, { source: 'ai' }),
      'wrong owner field': outfit('bob', 'x12', BASE),
      'updatedAt before createdAt': outfit('alice', 'x13', BASE, { updatedAt: now - 1 }),
      'name not a string': outfit('alice', 'x14', BASE, { name: 42 }),
    };
    for (const [label, data] of Object.entries(cases)) {
      await assertFails(createWithKey(db, 'alice', data), label);
    }
    const nine = ['top1', 'bottom1', 'shoe1', 'coat1', 'acc1', 'acc2', 'acc3', 'acc4', 'top2'];
    await assertFails(createWithKey(db, 'alice', outfit('alice', 'x15', nine)), 'nine pieces');
  });

  test('a key document must match its outfit', async () => {
    const db = alice();
    const data = outfit('alice', 'o1', BASE);
    const batch = writeBatch(db);
    batch.set(outfitRef(db, 'alice', 'o1'), data);
    batch.set(keyRef(db, 'alice', 'dress1.shoe1'), { outfitId: 'o1' });
    await assertFails(batch.commit());
  });
});

describe('concurrent saves (real transactions)', () => {
  /** The app's create transaction: read the key, then write both docs. */
  function appCreate(db, data) {
    return runTransaction(db, async (transaction) => {
      const key = await transaction.get(keyRef(db, 'alice', data.fingerprint));
      if (key.exists()) return { duplicateOf: key.data().outfitId };
      transaction.set(outfitRef(db, 'alice', data.id), data);
      transaction.set(keyRef(db, 'alice', data.fingerprint), { outfitId: data.id });
      return { created: data.id };
    });
  }

  test('two devices saving the same garments create one outfit', async () => {
    const results = await Promise.allSettled([
      appCreate(alice(), outfit('alice', 'deviceA', BASE)),
      appCreate(alice(), outfit('alice', 'deviceB', ['shoe1', 'bottom1', 'top1'])),
    ]);
    const created = results.filter((r) => r.status === 'fulfilled' && r.value.created);
    if (created.length !== 1) {
      throw new Error(`expected exactly one created outfit, got ${JSON.stringify(results)}`);
    }
    let outfits;
    await env.withSecurityRulesDisabled(async (context) => {
      outfits = await getDocs(collection(context.firestore(), 'users/alice/savedOutfits'));
    });
    if (outfits.size !== 1) throw new Error(`expected 1 stored outfit, found ${outfits.size}`);
  });
});

describe('updating saved outfits', () => {
  test('name, notes and favourite can change', async () => {
    await seedAliceOutfit();
    await assertSucceeds(updateDoc(outfitRef(alice(), 'alice', 'o1'), {
      name: 'Yeni ad', notes: 'Not', isFavorite: true, updatedAt: now + 10,
      revision: 1,
    }));
  });

  test('an update from an outdated copy is rejected (revision)', async () => {
    await seedAliceOutfit();
    const ref = outfitRef(alice(), 'alice', 'o1');
    // Device B favourites first: revision 0 -> 1.
    await assertSucceeds(updateDoc(ref, { isFavorite: true, updatedAt: now + 1, revision: 1 }));
    // Device A still holds revision 0 and renames: denied.
    await assertFails(updateDoc(ref, { name: 'Eski kopya', updatedAt: now + 2, revision: 1 }));
    // Missing revision bump or skipping ahead is denied too.
    await assertFails(updateDoc(ref, { name: 'Sürüm yok', updatedAt: now + 3 }));
    await assertFails(updateDoc(ref, { name: 'Atlama', updatedAt: now + 3, revision: 3 }));
    // Based on the latest revision: allowed.
    await assertSucceeds(updateDoc(ref, { name: 'Güncel', updatedAt: now + 4, revision: 2 }));
  });

  test('a new outfit must start at revision 0', async () => {
    await assertFails(createWithKey(alice(), 'alice', outfit('alice', 'r1', BASE, { revision: 5 })));
    await assertSucceeds(createWithKey(alice(), 'alice', outfit('alice', 'r2', BASE, { revision: 0 })));
  });

  test('ownerId, id, source and createdAt cannot change', async () => {
    await seedAliceOutfit();
    const ref = outfitRef(alice(), 'alice', 'o1');
    await assertFails(updateDoc(ref, { ownerId: 'bob', revision: 1 }));
    await assertFails(updateDoc(ref, { id: 'other', revision: 1 }));
    await assertFails(updateDoc(ref, { source: 'recommended', revision: 1 }));
    await assertFails(updateDoc(ref, { createdAt: now - 5, revision: 1 }));
  });

  test('favouriting still works after a garment was deleted', async () => {
    await seedAliceOutfit();
    await env.withSecurityRulesDisabled(async (context) => {
      await deleteDoc(doc(context.firestore(), 'users/alice/wardrobeItems/top1'));
    });
    await assertSucceeds(updateDoc(outfitRef(alice(), 'alice', 'o1'), {
      isFavorite: true, updatedAt: now + 1, revision: 1,
    }));
  });

  test('changing garments needs owned garments and moves the key', async () => {
    const before = await seedAliceOutfit();
    const db = alice();
    const ids = ['top2', 'bottom1', 'shoe1'];
    const next = outfit('alice', 'o1', ids, { updatedAt: now + 5, revision: 1 });

    // Without moving the key: denied.
    await assertFails(setDoc(outfitRef(db, 'alice', 'o1'), next));

    // Moving the key in the same batch: allowed.
    const batch = writeBatch(db);
    batch.set(outfitRef(db, 'alice', 'o1'), next);
    batch.delete(keyRef(db, 'alice', before.fingerprint));
    batch.set(keyRef(db, 'alice', next.fingerprint), { outfitId: 'o1' });
    await assertSucceeds(batch.commit());

    // A foreign garment is still rejected on edit.
    const foreign = outfit('alice', 'o1', ['bobtop', 'bottom1', 'shoe1'], { updatedAt: now + 6, revision: 2 });
    const bad = writeBatch(db);
    bad.set(outfitRef(db, 'alice', 'o1'), foreign);
    bad.delete(keyRef(db, 'alice', next.fingerprint));
    bad.set(keyRef(db, 'alice', foreign.fingerprint), { outfitId: 'o1' });
    await assertFails(bad.commit());
  });

  test('changing garments must remove the old key in the same write', async () => {
    const before = await seedAliceOutfit();
    const db = alice();
    const next = outfit('alice', 'o1', ['top2', 'bottom1', 'shoe1'], { updatedAt: now + 5, revision: 1 });
    const batch = writeBatch(db);
    batch.set(outfitRef(db, 'alice', 'o1'), next);
    batch.set(keyRef(db, 'alice', next.fingerprint), { outfitId: 'o1' });
    // Old key left behind: denied.
    await assertFails(batch.commit());
    let oldKey;
    await env.withSecurityRulesDisabled(async (context) => {
      oldKey = await getDoc(keyRef(context.firestore(), 'alice', before.fingerprint));
    });
    if (!oldKey.exists()) throw new Error('old key should still exist after a rejected write');
  });

  test('an 8-piece edit with a key move fits the access budget', async () => {
    const before = await seedAliceOutfit('big', ['top1', 'bottom1', 'shoe1', 'coat1', 'acc1', 'acc2', 'acc3']);
    const db = alice();
    const eight = ['top1', 'bottom1', 'shoe1', 'coat1', 'acc1', 'acc2', 'acc3', 'acc4'];
    const next = outfit('alice', 'big', eight, { updatedAt: now + 5, revision: 1 });
    const batch = writeBatch(db);
    batch.set(outfitRef(db, 'alice', 'big'), next);
    batch.delete(keyRef(db, 'alice', before.fingerprint));
    batch.set(keyRef(db, 'alice', next.fingerprint), { outfitId: 'big' });
    await assertSucceeds(batch.commit());
  });

  test('editing into an existing outfit\'s garments is a duplicate', async () => {
    await seedAliceOutfit('o1', BASE);
    const second = await seedAliceOutfit('o2', ['dress1', 'shoe1']);
    const db = alice();
    const batch = writeBatch(db);
    batch.set(outfitRef(db, 'alice', 'o2'), outfit('alice', 'o2', BASE, { updatedAt: now + 1, revision: 1 }));
    batch.delete(keyRef(db, 'alice', second.fingerprint));
    batch.set(keyRef(db, 'alice', fingerprintOf(BASE)), { outfitId: 'o2' });
    await assertFails(batch.commit());
  });
});

describe('deleting saved outfits', () => {
  test('a key cannot be removed while its outfit uses it', async () => {
    const data = await seedAliceOutfit();
    await assertFails(deleteDoc(keyRef(alice(), 'alice', data.fingerprint)));
  });

  test('an outfit cannot be deleted without its key', async () => {
    await seedAliceOutfit();
    await assertFails(deleteDoc(outfitRef(alice(), 'alice', 'o1')));
  });

  test('the owner deletes outfit and key together; garments remain', async () => {
    const data = await seedAliceOutfit();
    const db = alice();
    const batch = writeBatch(db);
    batch.delete(outfitRef(db, 'alice', 'o1'));
    batch.delete(keyRef(db, 'alice', data.fingerprint));
    await assertSucceeds(batch.commit());
    for (const id of BASE) {
      const snapshot = await getDoc(doc(db, `users/alice/wardrobeItems/${id}`));
      if (!snapshot.exists()) throw new Error(`garment ${id} was deleted`);
    }
  });

  test('key documents cannot be rewritten to point elsewhere', async () => {
    const data = await seedAliceOutfit();
    await assertFails(setDoc(keyRef(alice(), 'alice', data.fingerprint), { outfitId: 'o2' }));
  });
});

// ---------------------------------------------------------------------------
// Wear history (Commit #16)
// ---------------------------------------------------------------------------

const DAY = '2025-12-13';
const entryRef = (db, uid, id) => doc(db, `users/${uid}/wearHistory/${id}`);
const wearKeyRef = (db, uid, localDate, ids) =>
  doc(db, `users/${uid}/wearKeys/w-${localDate}-${fingerprintOf(ids)}`);
const garmentRef = (db, uid, id) => doc(db, `users/${uid}/wardrobeItems/${id}`);

function snapshot(id) {
  return { clothingItemId: id, name: id, category: 'tops', color: 'siyah', photoReference: null };
}

function wearEntry(ownerId, id, ids, extra = {}) {
  return {
    id,
    ownerId,
    outfitId: null,
    outfitName: 'Kombin',
    clothingItemIds: ids,
    fingerprint: fingerprintOf(ids),
    garmentSnapshots: ids.map(snapshot),
    wornAt: now,
    localDate: DAY,
    timeZoneOffsetMinutes: 180,
    source: ids.length === 1 ? 'singleItem' : 'saved',
    dirtyItemIds: [],
    notes: null,
    createdAt: now,
    updatedAt: now,
    ...extra,
  };
}

/**
 * Records a wear the way FirestoreWearHistoryRepository does: one
 * transaction reading the garments, then writing entry, day key and the
 * garments' counters / laundry.
 */
function recordWear(db, uid, data, { skipKey = false, garmentPatch = {} } = {}) {
  return runTransaction(db, async (tx) => {
    const garments = [];
    for (const id of data.clothingItemIds) {
      garments.push(await tx.get(garmentRef(db, uid, id)));
    }
    tx.set(entryRef(db, uid, data.id), data);
    if (!skipKey) {
      tx.set(wearKeyRef(db, uid, data.localDate, data.clothingItemIds), { entryId: data.id });
    }
    for (const snap of garments) {
      const current = snap.data() ?? {};
      const dirty = data.dirtyItemIds.includes(snap.id);
      tx.update(snap.ref, {
        wearCount: (current.wearCount ?? 0) + 1,
        lastWornAt: data.wornAt,
        lastWearEntryId: data.id,
        ...(dirty ? { laundryStatus: 'dirty', laundryMutationId: data.id } : {}),
        updatedAt: now + 1,
        ...(garmentPatch[snap.id] ?? {}),
      });
    }
  });
}

/** Undo / delete: removes entry + key, decrements counters, and returns a
 *  garment to clean only if it is still dirty because of this entry. */
function removeWear(db, uid, data, { revertLaundry }) {
  return runTransaction(db, async (tx) => {
    // Like the app: a record that is already gone is a no-op.
    if (!(await tx.get(entryRef(db, uid, data.id))).exists()) return false;
    const garments = [];
    for (const id of data.clothingItemIds) {
      garments.push(await tx.get(garmentRef(db, uid, id)));
    }
    tx.delete(entryRef(db, uid, data.id));
    tx.delete(wearKeyRef(db, uid, data.localDate, data.clothingItemIds));
    for (const snap of garments) {
      if (!snap.exists()) continue;
      const current = snap.data();
      const ownsLaundry = revertLaundry &&
        data.dirtyItemIds.includes(snap.id) &&
        current.laundryStatus === 'dirty' &&
        current.laundryMutationId === data.id;
      tx.update(snap.ref, {
        wearCount: Math.max(0, (current.wearCount ?? 0) - 1),
        lastWearEntryId: data.id,
        ...(ownsLaundry ? { laundryStatus: 'clean', laundryMutationId: null } : {}),
        updatedAt: now + 2,
      });
    }
    return true;
  });
}

describe('wear history: access', () => {
  test('signed-out users can neither read nor record', async () => {
    const data = wearEntry('alice', 'w1', BASE);
    await assertFails(getDocs(collection(anon(), 'users/alice/wearHistory')));
    await assertFails(recordWear(anon(), 'alice', data));
  });

  test("another user can't read or write someone's history", async () => {
    const data = wearEntry('alice', 'w1', BASE);
    await assertSucceeds(recordWear(alice(), 'alice', data));
    await assertFails(getDoc(entryRef(bob(), 'alice', 'w1')));
    await assertFails(getDocs(collection(bob(), 'users/alice/wearHistory')));
    await assertFails(updateDoc(entryRef(bob(), 'alice', 'w1'), { notes: 'x', updatedAt: now + 5 }));
    await assertFails(deleteDoc(entryRef(bob(), 'alice', 'w1')));
  });

  test("garments of another user can't be recorded", async () => {
    // bobtop lives in bob's wardrobe: alice cannot write a record that
    // references it, even without touching any garment.
    const db = alice();
    const batch = writeBatch(db);
    const data = wearEntry('alice', 'w2', ['top1', 'bobtop']);
    batch.set(entryRef(db, 'alice', 'w2'), data);
    batch.set(wearKeyRef(db, 'alice', DAY, data.clothingItemIds), { entryId: 'w2' });
    await assertFails(batch.commit());
  });
});

describe('wear history: recording', () => {
  test('entry, day key and garment counters are written together', async () => {
    const data = wearEntry('alice', 'w1', BASE, { dirtyItemIds: ['top1', 'bottom1'] });
    await assertSucceeds(recordWear(alice(), 'alice', data));
    const top = (await getDoc(garmentRef(alice(), 'alice', 'top1'))).data();
    const shoe = (await getDoc(garmentRef(alice(), 'alice', 'shoe1'))).data();
    assert.equal(top.wearCount, 1);
    assert.equal(top.laundryStatus, 'dirty');
    assert.equal(top.laundryMutationId, 'w1');
    assert.equal(shoe.laundryStatus, 'clean');
  });

  test('a single garment can be recorded on its own', async () => {
    await assertSucceeds(recordWear(alice(), 'alice', wearEntry('alice', 'w1', ['coat1'])));
  });

  test('an 8-piece record fits the rules access budget', async () => {
    const ids = ['top1', 'top2', 'bottom1', 'shoe1', 'acc1', 'acc2', 'acc3', 'acc4'];
    await assertSucceeds(recordWear(alice(), 'alice', wearEntry('alice', 'w8', ids)));
  });

  test('an entry without its day key is rejected', async () => {
    await assertFails(recordWear(alice(), 'alice', wearEntry('alice', 'w1', BASE), { skipKey: true }));
  });

  test('invalid records are rejected', async () => {
    const bad = [
      { wornAt: Date.now() + 60 * 60 * 1000 },          // future
      { dirtyItemIds: ['coat1'] },                     // not part of record
      { dirtyItemIds: ['top1', 'top1'] },              // duplicates
      { notes: 'x'.repeat(501) },                      // note too long
      { source: 'singleItem' },                        // 3 pieces, singleItem
      { source: 'magic' },
      { localDate: '13.12.2025' },
      { timeZoneOffsetMinutes: 2000 },
      { outfitName: '' },
      { ownerId: 'bob' },
      { secret: 'x' },                                 // unknown field
      { garmentSnapshots: [snapshot('top1')] },        // snapshots mismatch
      { fingerprint: 'top1.bottom1.shoe1' },           // unsorted
    ];
    for (const [index, extra] of bad.entries()) {
      const data = wearEntry('alice', `bad${index}`, BASE, extra);
      await assertFails(recordWear(alice(), 'alice', data), `case ${index}`);
    }
    const dupIds = wearEntry('alice', 'dup', ['top1', 'top1', 'shoe1']);
    await assertFails(recordWear(alice(), 'alice', dupIds));
  });

  test('the same garments on the same day are recorded only once', async () => {
    await assertSucceeds(recordWear(alice(), 'alice', wearEntry('alice', 'w1', BASE)));
    // Same pieces in another order, new entry id.
    const again = wearEntry('alice', 'w2', ['shoe1', 'bottom1', 'top1']);
    await assertFails(recordWear(alice(), 'alice', again));
    // A different outfit on the same day is fine.
    await assertSucceeds(recordWear(alice(), 'alice', wearEntry('alice', 'w3', ['dress1', 'shoe1'])));
    // The same outfit on another day too.
    await assertSucceeds(recordWear(alice(), 'alice',
      wearEntry('alice', 'w4', BASE, { localDate: '2025-12-12', wornAt: now - 86400000 })));
  });

  test('concurrent duplicate records: exactly one wins', async () => {
    const a = recordWear(alice(), 'alice', wearEntry('alice', 'wa', BASE));
    const b = recordWear(env.authenticatedContext('alice').firestore(), 'alice',
      wearEntry('alice', 'wb', ['shoe1', 'top1', 'bottom1']));
    const results = await Promise.allSettled([a, b]);
    assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
    const top = (await getDoc(garmentRef(alice(), 'alice', 'top1'))).data();
    assert.equal(top.wearCount, 1);
  });

  test('a failing garment write rolls the whole record back', async () => {
    const data = wearEntry('alice', 'w1', BASE);
    // One garment gets an invalid laundry value: nothing may be written.
    await assertFails(recordWear(alice(), 'alice', data,
      { garmentPatch: { shoe1: { laundryStatus: 'muddy' } } }));
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      assert.equal((await getDoc(entryRef(db, 'alice', 'w1'))).exists(), false);
      assert.equal((await getDoc(wearKeyRef(db, 'alice', DAY, BASE))).exists(), false);
      assert.equal((await getDoc(garmentRef(db, 'alice', 'top1'))).data().wearCount, undefined);
    });
  });
});

describe('wear history: counters', () => {
  test('wear counters cannot be changed without a record', async () => {
    await assertFails(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { wearCount: 1, lastWearEntryId: 'ghost', updatedAt: now + 1 }));
    await assertFails(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { wearCount: 7, updatedAt: now + 1 }));
    await assertFails(setDoc(garmentRef(alice(), 'alice', 'new1'),
      { ...garment('alice', 'new1', 'tops'), wearCount: 3 }));
    // Ordinary edits still work.
    await assertSucceeds(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { laundryStatus: 'dirty', updatedAt: now + 1 }));
  });
});

describe('wear history: editing, undo and delete', () => {
  test('only the note can be edited', async () => {
    await recordWear(alice(), 'alice', wearEntry('alice', 'w1', BASE));
    const ref = entryRef(alice(), 'alice', 'w1');
    await assertSucceeds(updateDoc(ref, { notes: 'Toplantı', updatedAt: now + 10 }));
    await assertFails(updateDoc(ref, { notes: 'x'.repeat(501), updatedAt: now + 11 }));
    await assertFails(updateDoc(ref, { wornAt: now - 1000, updatedAt: now + 11 }));
    await assertFails(updateDoc(ref, { dirtyItemIds: ['top1'], updatedAt: now + 11 }));
    await assertFails(updateDoc(ref, { ownerId: 'bob', updatedAt: now + 11 }));
  });

  test('entry and key are only removed together', async () => {
    const data = wearEntry('alice', 'w1', BASE);
    await recordWear(alice(), 'alice', data);
    await assertFails(deleteDoc(entryRef(alice(), 'alice', 'w1')));
    await assertFails(deleteDoc(wearKeyRef(alice(), 'alice', DAY, BASE)));
    await assertFails(setDoc(wearKeyRef(alice(), 'alice', DAY, BASE), { entryId: 'other' }));
    await assertSucceeds(removeWear(alice(), 'alice', data, { revertLaundry: false }));
    // Garments stay; counter back to 0.
    const top = (await getDoc(garmentRef(alice(), 'alice', 'top1'))).data();
    assert.equal(top.wearCount, 0);
  });

  test('undo only reverts laundry still owned by the record', async () => {
    const data = wearEntry('alice', 'w1', BASE, { dirtyItemIds: ['top1', 'bottom1'] });
    await recordWear(alice(), 'alice', data);
    // Meanwhile (another device): top1 washed and marked dirty again by hand.
    await assertSucceeds(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { laundryStatus: 'clean', laundryMutationId: null, updatedAt: now + 3 }));
    await assertSucceeds(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { laundryStatus: 'dirty', updatedAt: now + 4 }));
    await assertSucceeds(removeWear(alice(), 'alice', data, { revertLaundry: true }));
    const top = (await getDoc(garmentRef(alice(), 'alice', 'top1'))).data();
    const bottom = (await getDoc(garmentRef(alice(), 'alice', 'bottom1'))).data();
    assert.equal(top.laundryStatus, 'dirty');     // later change kept
    assert.equal(bottom.laundryStatus, 'clean');  // reverted
    assert.equal(top.wearCount, 0);
  });

  test('history survives a deleted garment and can still be removed', async () => {
    const data = wearEntry('alice', 'w1', BASE);
    await recordWear(alice(), 'alice', data);
    await assertSucceeds(deleteDoc(garmentRef(alice(), 'alice', 'shoe1')));
    assert.equal((await getDoc(entryRef(alice(), 'alice', 'w1'))).exists(), true);
    await assertSucceeds(removeWear(alice(), 'alice', data, { revertLaundry: true }));
  });
});

describe('wear history: concurrent removal', () => {
  test('undo and delete of the same record at once count only once', async () => {
    const data = wearEntry('alice', 'w1', BASE, { dirtyItemIds: ['top1'] });
    await recordWear(alice(), 'alice', data);
    const other = env.authenticatedContext('alice').firestore();
    const results = await Promise.allSettled([
      removeWear(alice(), 'alice', data, { revertLaundry: true }),
      removeWear(other, 'alice', data, { revertLaundry: false }),
    ]);
    // Exactly one removal is applied. The other one either sees the record
    // gone (no-op) or is refused as a whole (the app then re-reads and
    // reports "already removed"); it never writes anything.
    assert.equal(results.filter((r) => r.status === 'fulfilled' && r.value === true).length, 1);
    for (const r of results) {
      if (r.status === 'rejected') assert.equal(r.reason.code, 'permission-denied');
    }
    const top = (await getDoc(garmentRef(alice(), 'alice', 'top1'))).data();
    assert.equal(top.wearCount, 0);
    assert.equal((await getDoc(entryRef(alice(), 'alice', 'w1'))).exists(), false);
  });

  test('removing two records of one garment at once keeps the counter right', async () => {
    const a = wearEntry('alice', 'wa', BASE);
    const b = wearEntry('alice', 'wb', ['top1', 'dress1'],
      { localDate: '2025-12-12', wornAt: now - 86400000 });
    await recordWear(alice(), 'alice', a);
    await recordWear(alice(), 'alice', b);
    assert.equal((await getDoc(garmentRef(alice(), 'alice', 'top1'))).data().wearCount, 2);
    const other = env.authenticatedContext('alice').firestore();
    await Promise.all([
      removeWear(alice(), 'alice', a, { revertLaundry: true }),
      removeWear(other, 'alice', b, { revertLaundry: true }),
    ]);
    assert.equal((await getDoc(garmentRef(alice(), 'alice', 'top1'))).data().wearCount, 0);
  });

  test('a stale counter write is rejected after a concurrent removal', async () => {
    const data = wearEntry('alice', 'w1', BASE);
    await recordWear(alice(), 'alice', data);
    await removeWear(alice(), 'alice', data, { revertLaundry: false });
    // Replaying the decrement without removing a record is refused.
    await assertFails(updateDoc(garmentRef(alice(), 'alice', 'top1'),
      { wearCount: -1, lastWearEntryId: 'w1', updatedAt: now + 9 }));
    await assertFails(updateDoc(garmentRef(alice(), 'alice', 'shoe1'),
      { wearCount: 1, lastWearEntryId: 'w1', updatedAt: now + 9 }));
  });

  test('undo leaves later laundry changes on other garments alone', async () => {
    const data = wearEntry('alice', 'w1', BASE, { dirtyItemIds: ['top1', 'bottom1'] });
    await recordWear(alice(), 'alice', data);
    // bottom1 washed and dirtied again by a later wear (another record).
    await assertSucceeds(updateDoc(garmentRef(alice(), 'alice', 'bottom1'),
      { laundryStatus: 'clean', laundryMutationId: null, updatedAt: now + 3 }));
    const later = wearEntry('alice', 'w2', ['bottom1', 'dress1'],
      { localDate: '2025-12-14', wornAt: now + 1000, dirtyItemIds: ['bottom1'] });
    await assertSucceeds(recordWear(alice(), 'alice', later));
    await assertSucceeds(removeWear(alice(), 'alice', data, { revertLaundry: true }));
    const bottom = (await getDoc(garmentRef(alice(), 'alice', 'bottom1'))).data();
    assert.equal(bottom.laundryStatus, 'dirty');
    assert.equal(bottom.laundryMutationId, 'w2');
    assert.equal(bottom.wearCount, 1);
  });
});

// ---------------------------------------------------------------------------
// Stil Kutusu (Commit #17)
// ---------------------------------------------------------------------------

const wishRef = (db, uid, id) => doc(db, `users/${uid}/styleBoxWishlist/${id}`);
const feedbackRef = (db, uid, id) => doc(db, `users/${uid}/styleBoxFeedback/${id}`);
const wish = (uid, id, extra = {}) =>
  ({ ownerId: uid, templateId: id, createdAt: now, updatedAt: now, ...extra });
const feedback = (uid, id, extra = {}) => ({
  ownerId: uid, templateId: id, feedbackType: 'notInterested',
  linkedClothingItemId: null, createdAt: now, updatedAt: now, ...extra,
});

describe('style box: wishlist', () => {
  test('owner can add, read and remove', async () => {
    const ref = wishRef(alice(), 'alice', 'top-white-basic-tee');
    await assertSucceeds(setDoc(ref, wish('alice', 'top-white-basic-tee')));
    await assertSucceeds(getDoc(ref));
    await assertSucceeds(getDocs(collection(alice(), 'users/alice/styleBoxWishlist')));
    await assertSucceeds(updateDoc(ref, { updatedAt: now + 5 }));
    await assertSucceeds(deleteDoc(ref));
  });

  test('signed-out users and other users are refused', async () => {
    await assertSucceeds(setDoc(wishRef(alice(), 'alice', 'acc-belt'), wish('alice', 'acc-belt')));
    await assertFails(getDoc(wishRef(anon(), 'alice', 'acc-belt')));
    await assertFails(setDoc(wishRef(anon(), 'alice', 'acc-bag'), wish('alice', 'acc-bag')));
    await assertFails(getDoc(wishRef(bob(), 'alice', 'acc-belt')));
    await assertFails(getDocs(collection(bob(), 'users/alice/styleBoxWishlist')));
    await assertFails(setDoc(wishRef(bob(), 'alice', 'acc-bag'), wish('alice', 'acc-bag')));
    await assertFails(setDoc(wishRef(bob(), 'alice', 'acc-bag'), wish('bob', 'acc-bag')));
    await assertFails(deleteDoc(wishRef(bob(), 'alice', 'acc-belt')));
  });

  test('invalid fields and identities are rejected', async () => {
    const id = 'shoe-loafer';
    const ref = wishRef(alice(), 'alice', id);
    for (const bad of [
      wish('bob', id),                       // foreign owner
      wish('alice', 'shoe-classic'),         // templateId ≠ document
      wish('alice', id, { createdAt: 'x' }),
      wish('alice', id, { updatedAt: now - 1 }),
      wish('alice', id, { price: 100 }),     // unknown field
    ]) {
      await assertFails(setDoc(ref, bad));
    }
    await assertFails(setDoc(wishRef(alice(), 'alice', 'Bad_ID!'), wish('alice', 'Bad_ID!')));
    await assertSucceeds(setDoc(ref, wish('alice', id)));
    // Immutable after creation.
    await assertFails(updateDoc(ref, { ownerId: 'bob' }));
    await assertFails(updateDoc(ref, { templateId: 'shoe-classic' }));
    await assertFails(updateDoc(ref, { createdAt: now + 1, updatedAt: now + 1 }));
  });
});

describe('style box: feedback', () => {
  test('hide and restore', async () => {
    const ref = feedbackRef(alice(), 'alice', 'outer-raincoat');
    await assertSucceeds(setDoc(ref, feedback('alice', 'outer-raincoat')));
    await assertSucceeds(deleteDoc(ref));
  });

  test('"already owned" links only to the user\'s own garment', async () => {
    const id = 'top-white-basic-tee';
    const ref = feedbackRef(alice(), 'alice', id);
    await assertSucceeds(setDoc(ref, feedback('alice', id,
      { feedbackType: 'alreadyOwned', linkedClothingItemId: 'top1' })));
    await assertSucceeds(updateDoc(ref, { linkedClothingItemId: null, updatedAt: now + 3 }));
    // Missing garment, another user's garment, hidden + link.
    await assertFails(updateDoc(ref, { linkedClothingItemId: 'ghost', updatedAt: now + 4 }));
    await assertFails(updateDoc(ref, { linkedClothingItemId: 'bobtop', updatedAt: now + 4 }));
    await assertFails(setDoc(feedbackRef(alice(), 'alice', 'acc-bag'), feedback('alice', 'acc-bag',
      { feedbackType: 'notInterested', linkedClothingItemId: 'top1' })));
  });

  test('invalid feedback is rejected', async () => {
    const id = 'acc-scarf';
    const ref = feedbackRef(alice(), 'alice', id);
    for (const bad of [
      feedback('alice', id, { feedbackType: 'love' }),
      feedback('bob', id),
      feedback('alice', 'acc-belt'),
      feedback('alice', id, { linkedClothingItemId: 42, feedbackType: 'alreadyOwned' }),
      feedback('alice', id, { score: 99 }),
    ]) {
      await assertFails(setDoc(ref, bad));
    }
    const { linkedClothingItemId, ...withoutLink } = feedback('alice', id);
    await assertFails(setDoc(ref, withoutLink));
    await assertFails(setDoc(feedbackRef(bob(), 'alice', id), feedback('alice', id)));
    await assertFails(getDoc(feedbackRef(bob(), 'alice', id)));
    await assertFails(getDoc(feedbackRef(anon(), 'alice', id)));
  });

  test('feedback and wishlist removal in one write', async () => {
    const id = 'shoe-white-sneaker';
    const db = alice();
    await assertSucceeds(setDoc(wishRef(db, 'alice', id), wish('alice', id)));
    const batch = writeBatch(db);
    batch.set(feedbackRef(db, 'alice', id), feedback('alice', id,
      { feedbackType: 'alreadyOwned', linkedClothingItemId: 'shoe1' }));
    batch.delete(wishRef(db, 'alice', id));
    await assertSucceeds(batch.commit());
    assert.equal((await getDoc(wishRef(db, 'alice', id))).exists(), false);
  });

  test('earlier collections keep their rules', async () => {
    // Stil Kutusu adds no path into garments, outfits or history.
    await assertFails(setDoc(doc(alice(), 'users/alice/styleBoxCache/x'), { a: 1 }));
    // A virtual candidate ID can never become a garment, even when the
    // document is otherwise valid.
    const virtualId = 'stylebox-candidate:top-polo';
    await assertFails(setDoc(doc(alice(), `users/alice/wardrobeItems/${virtualId}`),
      garment('alice', virtualId, 'tops')));
    await assertSucceeds(setDoc(doc(alice(), 'users/alice/wardrobeItems/real-polo'),
      garment('alice', 'real-polo', 'tops')));
  });
});

// ---------------------------------------------------------------------------
// Alışveriş asistanı (Commit #18)
// ---------------------------------------------------------------------------

const shopItem = (uid, id, extra = {}) => ({
  id,
  ownerId: uid,
  templateId: id.startsWith('manual-') ? null : id,
  name: 'Beyaz basic tişört',
  category: 'tops',
  preferredColor: 'beyaz',
  preferredSize: null,
  preferredBrand: null,
  preferredRetailerId: null,
  targetPriceMinor: 45000,
  actualPriceMinor: null,
  currencyCode: 'TRY',
  priority: 'normal',
  status: 'wishlist',
  notes: null,
  linkedClothingItemId: null,
  createdAt: now,
  updatedAt: now,
  purchasedAt: null,
  ...extra,
});
const prefsRef = (db, uid, id = 'default') => doc(db, `users/${uid}/shoppingPreferences/${id}`);
const budgetRef = (db, uid, month) => doc(db, `users/${uid}/shoppingBudgets/${month}`);
const budget = (uid, month, extra = {}) => ({
  ownerId: uid, month, limitMinor: 300000, currencyCode: 'TRY',
  createdAt: now, updatedAt: now, ...extra,
});
const prefs = (uid, extra = {}) => ({
  ownerId: uid,
  preferredRetailerIds: ['trendyol'],
  preferredBrands: [],
  avoidedBrands: [],
  department: 'unspecified',
  topSize: 'M',
  bottomSize: null,
  shoeSize: '42',
  preferredColors: [],
  avoidedColors: [],
  fit: null,
  monthlyBudgetMinor: 250000,
  maxItemPriceMinor: null,
  currencyCode: 'TRY',
  createdAt: now,
  updatedAt: now,
  ...extra,
});

describe('shopping: list items', () => {
  test('signed-out and other users are refused', async () => {
    const id = 'top-white-basic-tee';
    await assertFails(setDoc(wishRef(anon(), 'alice', id), shopItem('alice', id)));
    await assertFails(setDoc(wishRef(bob(), 'alice', id), shopItem('alice', id)));
    await assertFails(setDoc(wishRef(bob(), 'alice', id), shopItem('bob', id)));
    await assertSucceeds(setDoc(wishRef(alice(), 'alice', id), shopItem('alice', id)));
    await assertFails(getDoc(wishRef(bob(), 'alice', id)));
    await assertFails(updateDoc(wishRef(bob(), 'alice', id), { priority: 'high', updatedAt: now + 1 }));
    await assertFails(deleteDoc(wishRef(bob(), 'alice', id)));
  });

  test('template and manual items with full shopping data', async () => {
    const db = alice();
    await assertSucceeds(setDoc(wishRef(db, 'alice', 'shoe-loafer'), shopItem('alice', 'shoe-loafer',
      { priority: 'high', status: 'researching', preferredRetailerId: 'trendyol', notes: 'Kahve' })));
    await assertSucceeds(setDoc(wishRef(db, 'alice', 'manual-abc123def'), shopItem('alice', 'manual-abc123def',
      { name: 'Yağmur botu', category: 'shoes', targetPriceMinor: null })));
    // Manual items need a name and a manual ID; template IDs must match.
    await assertFails(setDoc(wishRef(db, 'alice', 'manual-xyz789abc'), shopItem('alice', 'manual-xyz789abc',
      { name: null })));
    await assertFails(setDoc(wishRef(db, 'alice', 'free-form'), shopItem('alice', 'free-form',
      { templateId: null })));
    await assertFails(setDoc(wishRef(db, 'alice', 'acc-belt'), shopItem('alice', 'acc-belt',
      { templateId: 'acc-bag' })));
    // Template ID can't change later.
    await assertFails(updateDoc(wishRef(db, 'alice', 'shoe-loafer'), { templateId: null, updatedAt: now + 1 }));
  });

  test('negative, fractional or huge prices are rejected', async () => {
    const id = 'acc-belt';
    const ref = wishRef(alice(), 'alice', id);
    for (const bad of [-1, 12.5, '450', 1000000001]) {
      await assertFails(setDoc(ref, shopItem('alice', id, { targetPriceMinor: bad })));
    }
    await assertSucceeds(setDoc(ref, shopItem('alice', id, { targetPriceMinor: 0 })));
  });

  test('invalid currency, status or priority is rejected', async () => {
    const id = 'acc-bag';
    const ref = wishRef(alice(), 'alice', id);
    for (const bad of [
      { currencyCode: 'GBP' },
      { currencyCode: 'try' },
      { status: 'shipped' },
      { priority: 'urgent' },
      { category: 'hats' },
      { trackingId: 'x' },        // unknown field
      { notes: 'x'.repeat(501) },
    ]) {
      await assertFails(setDoc(ref, shopItem('alice', id, bad)));
    }
  });

  test('purchases are consistent', async () => {
    const id = 'top-white-basic-tee';
    const ref = wishRef(alice(), 'alice', id);
    await assertSucceeds(setDoc(ref, shopItem('alice', id)));
    // Purchased needs a date; purchase data needs the purchased status.
    await assertFails(updateDoc(ref, { status: 'purchased', updatedAt: now + 1 }));
    await assertFails(updateDoc(ref, { actualPriceMinor: 40000, updatedAt: now + 1 }));
    await assertFails(updateDoc(ref, { purchasedAt: now, updatedAt: now + 1 }));
    await assertSucceeds(updateDoc(ref, {
      status: 'purchased', actualPriceMinor: 42050, purchasedAt: now, updatedAt: now + 1,
    }));
    // Undo: back to the list without purchase data.
    await assertFails(updateDoc(ref, { status: 'wishlist', updatedAt: now + 2 }));
    await assertSucceeds(updateDoc(ref, {
      status: 'wishlist', actualPriceMinor: null, purchasedAt: null, updatedAt: now + 2,
    }));
  });

  test('only the user\'s own existing garment can be linked', async () => {
    const id = 'top-white-basic-tee';
    const ref = wishRef(alice(), 'alice', id);
    const purchased = { status: 'purchased', actualPriceMinor: 30000, purchasedAt: now };
    await assertSucceeds(setDoc(ref, shopItem('alice', id, purchased)));
    await assertFails(updateDoc(ref, { linkedClothingItemId: 'ghost', updatedAt: now + 1 }));
    await assertFails(updateDoc(ref, { linkedClothingItemId: 'bobtop', updatedAt: now + 1 }));
    await assertFails(updateDoc(ref, { linkedClothingItemId: '../x', updatedAt: now + 1 }));
    await assertSucceeds(updateDoc(ref, { linkedClothingItemId: 'top1', updatedAt: now + 1 }));
    // Deleting the list record leaves the garment alone.
    await assertSucceeds(deleteDoc(ref));
    assert.equal((await getDoc(doc(alice(), 'users/alice/wardrobeItems/top1'))).exists(), true);
  });

  test('#17 wishlist records stay valid and can be upgraded', async () => {
    const id = 'outer-raincoat';
    const ref = wishRef(alice(), 'alice', id);
    await env.withSecurityRulesDisabled(async (context) => {
      await setDoc(wishRef(context.firestore(), 'alice', id), wish('alice', id));
    });
    await assertSucceeds(getDoc(ref));
    // Old shape is still writable (Stil Kutusu keeps working)…
    await assertSucceeds(updateDoc(ref, { updatedAt: now + 1 }));
    // …and gains shopping fields on first edit.
    await assertSucceeds(updateDoc(ref, {
      id, name: 'Yağmurluk', category: 'outerwear', status: 'wishlist',
      priority: 'high', currencyCode: 'TRY', targetPriceMinor: 125050, updatedAt: now + 2,
    }));
    await assertFails(updateDoc(ref, { createdAt: now + 3, updatedAt: now + 3 }));
  });

  test('purchase history query is allowed for the owner only', async () => {
    const q = (db) => collection(db, 'users/alice/styleBoxWishlist');
    await assertSucceeds(getDocs(q(alice())));
    await assertFails(getDocs(q(bob())));
  });
});

describe('shopping: preferences and budgets', () => {
  test('valid preferences only in users/{uid}/shoppingPreferences/default', async () => {
    await assertSucceeds(setDoc(prefsRef(alice(), 'alice'), prefs('alice')));
    await assertSucceeds(getDoc(prefsRef(alice(), 'alice')));
    await assertFails(getDoc(prefsRef(bob(), 'alice')));
    await assertFails(setDoc(prefsRef(alice(), 'alice', 'other'), prefs('alice')));
    await assertFails(setDoc(prefsRef(bob(), 'alice'), prefs('bob')));
    for (const bad of [
      { department: 'kids' },
      { fit: 'tight' },
      { monthlyBudgetMinor: -5 },
      { maxItemPriceMinor: 99.9 },
      { currencyCode: 'BTC' },
      { cardNumber: '4111' },     // no payment data
      { topSize: 'X'.repeat(11) },
      { preferredBrands: Array(21).fill('a') },
    ]) {
      await assertFails(setDoc(prefsRef(alice(), 'alice'), prefs('alice', bad)));
    }
  });

  test('a valid monthly budget is stored per month', async () => {
    await assertSucceeds(setDoc(budgetRef(alice(), 'alice', '2026-12'), budget('alice', '2026-12')));
    await assertSucceeds(updateDoc(budgetRef(alice(), 'alice', '2026-12'),
      { limitMinor: 0, updatedAt: now + 1 }));
    await assertSucceeds(getDoc(budgetRef(alice(), 'alice', '2026-12')));
    await assertFails(getDoc(budgetRef(bob(), 'alice', '2026-12')));
    await assertFails(setDoc(budgetRef(alice(), 'alice', '2027-01'), budget('alice', '2026-12')));
    await assertFails(setDoc(budgetRef(alice(), 'alice', '2027-13'), budget('alice', '2027-13')));
    await assertFails(setDoc(budgetRef(alice(), 'alice', '2027-01'), budget('alice', '2027-01',
      { limitMinor: -100 })));
    await assertFails(setDoc(budgetRef(alice(), 'alice', '2027-01'), budget('alice', '2027-01',
      { currencyCode: 'GBP' })));
    await assertFails(setDoc(budgetRef(bob(), 'alice', '2027-01'), budget('alice', '2027-01')));
    await assertSucceeds(deleteDoc(budgetRef(alice(), 'alice', '2026-12')));
  });
});

// ---------------------------------------------------------------------------
// Account isolation matrix (Commit #21): every per-user collection the app
// uses (see lib/**/repositories) is readable and writable only by its owner.
// ---------------------------------------------------------------------------

const USER_COLLECTIONS = [
  ['wardrobeItems', 'top1'],
  ['savedOutfits', 'o-matrix'],
  ['savedOutfitKeys', 'k-matrix'],
  ['wearHistory', 'w-matrix'],
  ['wearKeys', 'wk-matrix'],
  ['styleBoxWishlist', 'acc-belt'],
  ['styleBoxFeedback', 'acc-belt'],
  ['shoppingPreferences', 'default'],
  ['shoppingBudgets', '2026-12'],
];

describe('account isolation across all user collections', () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      for (const [name, id] of USER_COLLECTIONS) {
        if (name === 'wardrobeItems') continue; // seeded by the base data
        await setDoc(doc(db, `users/alice/${name}/${id}`), {
          ownerId: 'alice',
          createdAt: now,
          updatedAt: now,
        });
      }
    });
  });

  for (const [name, id] of USER_COLLECTIONS) {
    test(`${name}: only the owner can read`, async () => {
      await assertSucceeds(getDoc(doc(alice(), `users/alice/${name}/${id}`)));
      await assertFails(getDoc(doc(bob(), `users/alice/${name}/${id}`)));
      await assertFails(getDoc(doc(anon(), `users/alice/${name}/${id}`)));
      await assertFails(getDocs(collection(bob(), `users/alice/${name}`)));
      await assertFails(getDocs(collection(anon(), `users/alice/${name}`)));
    });

    test(`${name}: nobody else can write or delete`, async () => {
      const target = `users/alice/${name}/${id}`;
      for (const db of [bob(), anon()]) {
        await assertFails(
          setDoc(doc(db, target), { ownerId: 'bob', createdAt: now, updatedAt: now }),
        );
        await assertFails(updateDoc(doc(db, target), { updatedAt: now + 1 }));
        await assertFails(deleteDoc(doc(db, target)));
      }
      // Bob cannot plant a record that claims to be Alice's in his folder.
      await assertFails(
        setDoc(doc(bob(), `users/bob/${name}/${id}`), {
          ownerId: 'alice', createdAt: now, updatedAt: now,
        }),
      );
    });
  }

  test('the user root document and unknown collections are closed', async () => {
    await assertFails(getDoc(doc(alice(), 'users/alice')));
    await assertFails(setDoc(doc(alice(), 'users/alice'), { a: 1 }));
    await assertFails(getDocs(collection(alice(), 'users')));
    await assertFails(setDoc(doc(alice(), 'users/alice/secrets/x'), { a: 1 }));
    await assertFails(getDocs(collection(alice(), 'users/alice/secrets')));
  });
});

// ---------------------------------------------------------------------------
// In-app account deletion: the same steps as AccountDataEraser
// (lib/features/account/services/account_data_eraser.dart), run as the owner
// against the real rules.
// ---------------------------------------------------------------------------

async function eraseAccountLikeTheApp(db, uid) {
  const user = `users/${uid}`;
  const commit = (paths) => {
    const batch = writeBatch(db);
    for (const path of paths) batch.delete(doc(db, path));
    return batch.commit();
  };
  const erasePaired = async (records, keys, keyIdOf) => {
    const recordDocs = (await getDocs(collection(db, `${user}/${records}`))).docs;
    const keyIds = new Set(
      (await getDocs(collection(db, `${user}/${keys}`))).docs.map((d) => d.id),
    );
    const groups = [];
    for (const record of recordDocs) {
      const group = [`${user}/${records}/${record.id}`];
      const keyIdValue = keyIdOf(record.data());
      if (keyIdValue && keyIds.delete(keyIdValue)) {
        group.push(`${user}/${keys}/${keyIdValue}`);
      }
      groups.push(group);
    }
    for (const id of keyIds) groups.push([`${user}/${keys}/${id}`]);
    // Several pair batches at once, like the app (parallelPairs).
    await Promise.all(groups.map(commit));
  };
  await erasePaired('savedOutfits', 'savedOutfitKeys', (d) => `fp-${d.fingerprint}`);
  await erasePaired('wearHistory', 'wearKeys', (d) => `w-${d.localDate}-${d.fingerprint}`);
  for (const name of ['styleBoxWishlist', 'styleBoxFeedback', 'shoppingBudgets']) {
    const docs = (await getDocs(collection(db, `${user}/${name}`))).docs;
    await commit(docs.map((d) => `${user}/${name}/${d.id}`));
  }
  await deleteDoc(doc(db, `${user}/shoppingPreferences/default`));
  const garments = (await getDocs(collection(db, `${user}/wardrobeItems`))).docs;
  await commit(garments.map((d) => `${user}/wardrobeItems/${d.id}`));
}

describe('in-app account deletion', () => {
  beforeEach(async () => {
    await seedAliceOutfit('o1', BASE);
    await seedAliceOutfit('o2', ['top2', 'bottom1', 'shoe1']);
    const entry = wearEntry('alice', 'w1', BASE);
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'users/alice/wearHistory/w1'), entry);
      await setDoc(
        doc(db, `users/alice/wearKeys/w-${entry.localDate}-${entry.fingerprint}`),
        { entryId: 'w1' },
      );
      // Keys whose record is already gone (e.g. an interrupted earlier run).
      await setDoc(doc(db, 'users/alice/savedOutfitKeys/fp-gone'), { outfitId: 'gone' });
      await setDoc(doc(db, 'users/alice/wearKeys/w-2026-01-01-gone'), { entryId: 'gone' });
      for (const name of ['styleBoxWishlist', 'styleBoxFeedback', 'shoppingBudgets']) {
        await setDoc(doc(db, `users/alice/${name}/x`), { ownerId: 'alice' });
      }
      await setDoc(doc(db, 'users/alice/shoppingPreferences/default'), { ownerId: 'alice' });
    });
  });

  async function aliceDocumentCount() {
    let total = 0;
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      for (const [name] of USER_COLLECTIONS) {
        total += (await getDocs(collection(db, `users/alice/${name}`))).size;
      }
    });
    return total;
  }

  test('the owner can erase every document, the app way', async () => {
    assert.ok((await aliceDocumentCount()) > 0);
    await assertSucceeds(eraseAccountLikeTheApp(alice(), 'alice'));
    assert.equal(await aliceDocumentCount(), 0);
    // Bob's data is untouched.
    let bobTopExists = false;
    await env.withSecurityRulesDisabled(async (context) => {
      const snap = await getDoc(doc(context.firestore(), 'users/bob/wardrobeItems/bobtop'));
      bobTopExists = snap.exists();
    });
    assert.ok(bobTopExists);
  });

  test('a paired record cannot be deleted without its key', async () => {
    await assertFails(deleteDoc(doc(alice(), 'users/alice/savedOutfits/o1')));
    await assertFails(deleteDoc(doc(alice(), 'users/alice/wearHistory/w1')));
  });

  test('nobody else can erase the account', async () => {
    await assertFails(eraseAccountLikeTheApp(bob(), 'alice'));
    await assertFails(eraseAccountLikeTheApp(anon(), 'alice'));
  });
});

// ---------------------------------------------------------------------------
// Store products ("Bu parçayı bul"): read-only for signed-in users.
// ---------------------------------------------------------------------------

describe('product offers', () => {
  const offer = {
    templateId: 'shoes-boots-black',
    active: true,
    rank: 1,
    retailerId: 'trendyol',
    brand: 'Örnek',
    title: 'Örnek bot',
    productUrl: 'https://www.trendyol.com/ornek',
  };

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'productOffers/o1'), offer);
    });
  });

  const appQuery = (db, max) => query(
    collection(db, 'productOffers'),
    where('templateId', '==', 'shoes-boots-black'),
    where('active', '==', true),
    orderBy('rank'),
    queryLimit(max),
  );

  test('signed-in users can read with the app query', async () => {
    await assertSucceeds(getDoc(doc(alice(), 'productOffers/o1')));
    await assertSucceeds(getDocs(appQuery(alice(), 20)));
  });

  test('large or unbounded lists are refused', async () => {
    await assertFails(getDocs(appQuery(alice(), 21)));
    await assertFails(getDocs(collection(alice(), 'productOffers')));
  });

  test('signed-out visitors cannot read', async () => {
    await assertFails(getDoc(doc(anon(), 'productOffers/o1')));
    await assertFails(getDocs(appQuery(anon(), 20)));
  });

  test('nobody can write from the app', async () => {
    await assertFails(setDoc(doc(alice(), 'productOffers/o2'), offer));
    await assertFails(updateDoc(doc(alice(), 'productOffers/o1'), { rank: 0 }));
    await assertFails(deleteDoc(doc(alice(), 'productOffers/o1')));
    await assertFails(setDoc(doc(anon(), 'productOffers/o3'), offer));
  });
});
