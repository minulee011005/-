// 여주린노: 웹 미리보기에서 등록한 곡을 온라인에 저장해요.
// 저장 공간을 쓸 수 없으면 load()는 null, save()는 'ok'가 아닌 값을 돌려줘요.
window.yjCloud = (function () {
  var dbPromise = null;
  function timeout(ms) {
    return new Promise(function (r) { setTimeout(function () { r(null); }, ms); });
  }
  function getDb() {
    if (!dbPromise) {
      var c = window.claude;
      dbPromise = (c && typeof c.use === 'function')
        ? Promise.race([c.use('db'), timeout(15000)]).catch(function () { return null; })
        : Promise.resolve(null);
    }
    return dbPromise;
  }
  return {
    load: async function () {
      var db = await getDb();
      if (!db) return null;
      try {
        var snap = await Promise.race([db.collection('songs').get(), timeout(10000)]);
        if (!snap) return null;
        var list = [];
        snap.docs.forEach(function (d) { if (d.exists) list.push(d.data()); });
        return JSON.stringify(list);
      } catch (e) {
        return null;
      }
    },
    save: async function (id, json) {
      var db = await getDb();
      if (!db) return 'none';
      var body = JSON.parse(json);
      for (var i = 0; i < 2; i++) {
        try {
          await db.doc('songs/' + id).set(body);
          return 'ok';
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
