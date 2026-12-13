// Firestore security rules tests. They run against the real Firestore
// emulator (not a fake), loading ../firestore.rules:
//
//   cd firestore-tests && npm ci && npm test
//
// `npm test` starts the emulator through the Firebase CLI (needs Java).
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
