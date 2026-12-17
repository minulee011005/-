// 여주린노: 웹 미리보기에서 등록한 곡을 온라인에 저장해요.
// 곡 목록은 한 번 구독해 두고, 저장 공간이 확인해 준 최신 목록을 돌려줘요.
window.yjCloud = (function () {
  var dbPromise = null;
  var latest = null;        // 마지막으로 받은 곡 목록 (JSON 문자열)
  var confirmed = false;    // 저장 공간이 확인해 준 목록인지 (캐시가 아닌지)
  var waiters = [];
  var listeners = [];
  var subscribed = false;

  function timeout(ms) {
    return new Promise(function (r) { setTimeout(function () { r(null); }, ms); });
  }
  function getDb() {
    if (!dbPromise) {
      var c = window.claude;
      dbPromise = (c && typeof c.use === 'function')
        ? Promise.race([c.use('db'), timeout(20000)]).catch(function () { return null; })
        : Promise.resolve(null);
      dbPromise.then(function (db) { if (!db) dbPromise = null; });
    }
    return dbPromise;
  }
  function subscribe(db) {
    if (subscribed) return;
    subscribed = true;
    db.collection('songs').onSnapshot(function (snap) {
      var list = [];
      snap.docs.forEach(function (d) { if (d.exists) list.push(d.data()); });
      var next = JSON.stringify(list);
      var changed = next !== latest;
      latest = next;
      if (!snap.metadata.fromCache) confirmed = true;
      if (confirmed) {
        var w = waiters; waiters = [];
        w.forEach(function (f) { f(); });
      }
      if (changed) listeners.forEach(function (f) { try { f(); } catch (e) {} });
    }, function () {
      subscribed = false;
      var w = waiters; waiters = [];
      w.forEach(function (f) { f(); });
    });
  }
  return {
    load: async function () {
      var db = await getDb();
      if (!db) return null;
      subscribe(db);
      if (!confirmed) {
        await Promise.race([
          new Promise(function (r) { waiters.push(r); }),
          timeout(12000),
        ]);
      }
      return latest;
    },
    listen: function (f) { listeners.push(f); },
    save: async function (id, json) {
      var db = await getDb();
      if (!db) return 'none';
      var body = JSON.parse(json);
      for (var i = 0; i < 2; i++) {
        try {
          var ref = db.doc('songs/' + id);
          await ref.set(body);
          // 진짜로 들어갔는지 다시 읽어서 확인해요.
          var snap = await ref.get();
          var got = snap.exists ? snap.data() : null;
          if (got && got.sheet === body.sheet && got.title === body.title &&
              got.capo === body.capo) {
            return 'ok';
          }
          if (i === 1) return 'mismatch';
          continue;
        } catch (e) {
          var code = (e && e.code) || 'error';
          if (code !== 'unavailable' || i === 1) return code;
          await timeout(800 + Math.random() * 800);
        }
      }
      return 'error';
    }
  };
})();
