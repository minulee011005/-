// 여주린노: 악보 사진을 골라 글자를 읽어요 (사진에서 악보 읽기).
// 글자 읽기(OCR)는 이 브라우저 안에서 해요. 사진은 어디에도 올리지 않아요.
// 읽은 글자를 [G]가사 형식으로 바꾸는 일은 Dart 쪽(lib/transcribe/sheet_photo_parser.dart)에서 해요.
//
// 글자 읽기에는 공개 라이브러리 Tesseract.js(Apache-2.0)를 써요. 처음 쓸 때만
// 라이브러리와 한글·영문 글자 데이터를 인터넷(cdn.jsdelivr.net)에서 내려받아요.
window.yjSheetPhoto = (function () {
  var LIB = 'https://cdn.jsdelivr.net/npm/tesseract.js@5.1.1/dist/tesseract.min.js';
  // 내려받은 파일이 바뀌지 않았는지 확인하는 값 (버전을 올리면 같이 바꿔야 해요).
  var LIB_HASH = 'sha384-GJqSu7vueQ9qN0E9yLPb3Wtpd7OrgK8KmYzC8T1IysG1bcvxvIO4qtYR/D3A991F';
  var MAX_SIDE = 2200;    // 너무 큰 사진은 줄여서 읽어요
  var MIN_SIDE = 1000;    // 너무 작은 그림은 키워서 읽어요
  // 코드 줄을 다시 읽을 때 허용하는 글자.
  // 0과 괄호를 빼서 D를 0으로, C를 ( 로 읽는 일을 막아요.
  var CHORD_CHARS = 'ABCDEFGMabdgijmsu#/123456789';

  var libLoading = null;
  function loadLib() {
    if (window.Tesseract) return Promise.resolve();
    if (!libLoading) {
      libLoading = new Promise(function (resolve, reject) {
        var s = document.createElement('script');
        s.src = LIB;
        s.integrity = LIB_HASH;
        s.crossOrigin = 'anonymous';
        s.onload = function () { resolve(); };
        s.onerror = function () { libLoading = null; reject(new Error('load')); };
        document.head.appendChild(s);
      });
    }
    return libLoading;
  }

  // 사진을 알맞은 크기의 그림판(canvas)으로 옮겨요.
  function toCanvas(file) {
    return createImageBitmap(file).then(function (bitmap) {
      var side = Math.max(bitmap.width, bitmap.height);
      var scale = 1;
      if (side > MAX_SIDE) scale = MAX_SIDE / side;
      else if (side < MIN_SIDE) scale = Math.min(2, MIN_SIDE / side);
      var canvas = document.createElement('canvas');
      canvas.width = Math.round(bitmap.width * scale);
      canvas.height = Math.round(bitmap.height * scale);
      var g = canvas.getContext('2d');
      g.fillStyle = '#fff';
      g.fillRect(0, 0, canvas.width, canvas.height);
      g.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      return canvas;
    });
  }

  // 조명 얼룩 지우기: 주변 밝기로 나눠서 종이는 하얗게, 글자는 까맣게 만들어요.
  // (한쪽이 어둡게 찍힌 사진에서 글자를 놓치지 않게 하려는 거예요.)
  function flatten(canvas) {
    var w = canvas.width, h = canvas.height;
    var g = canvas.getContext('2d');
    var img = g.getImageData(0, 0, w, h);
    var d = img.data;
    var B = 48;                                   // 밝기를 재는 칸의 크기
    var cols = Math.ceil(w / B), rows = Math.ceil(h / B);
    var sum = new Float64Array(cols * rows), count = new Float64Array(cols * rows);
    var gray = new Float32Array(w * h);
    for (var y = 0; y < h; y++) {
      var row = Math.floor(y / B) * cols;
      for (var x = 0; x < w; x++) {
        var i = (y * w + x) * 4;
        var v = 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2];
        gray[y * w + x] = v;
        var c = row + Math.floor(x / B);
        sum[c] += v; count[c] += 1;
      }
    }
    for (var k = 0; k < sum.length; k++) sum[k] = sum[k] / Math.max(1, count[k]);
    // 칸마다 평균보다 밝은 점들만 다시 평균 내요. 글자가 많은 칸도 종이 밝기가 나와요.
    var paper = new Float64Array(cols * rows), paperCount = new Float64Array(cols * rows);
    for (var py = 0; py < h; py++) {
      var prow = Math.floor(py / B) * cols;
      for (var px = 0; px < w; px++) {
        var pc = prow + Math.floor(px / B), pv = gray[py * w + px];
        if (pv >= sum[pc]) { paper[pc] += pv; paperCount[pc] += 1; }
      }
    }
    for (var k2 = 0; k2 < sum.length; k2++) {
      if (paperCount[k2] > 0) sum[k2] = paper[k2] / paperCount[k2];
    }
    for (var y2 = 0; y2 < h; y2++) {
      // 칸 가운데를 기준으로 위아래·좌우 칸의 밝기를 섞어 써요.
      var fy = Math.min(rows - 1, Math.max(0, y2 / B - 0.5));
      var r0 = Math.floor(fy), r1 = Math.min(rows - 1, r0 + 1), ty = fy - r0;
      for (var x2 = 0; x2 < w; x2++) {
        var fx = Math.min(cols - 1, Math.max(0, x2 / B - 0.5));
        var c0 = Math.floor(fx), c1 = Math.min(cols - 1, c0 + 1), tx = fx - c0;
        var base = (sum[r0 * cols + c0] * (1 - tx) + sum[r0 * cols + c1] * tx) * (1 - ty) +
                   (sum[r1 * cols + c0] * (1 - tx) + sum[r1 * cols + c1] * tx) * ty;
        var out = Math.min(255, gray[y2 * w + x2] / Math.max(1, base) * 245);
        var j = (y2 * w + x2) * 4;
        d[j] = d[j + 1] = d[j + 2] = out; d[j + 3] = 255;
      }
    }
    g.putImageData(img, 0, 0);
    return canvas;
  }

  // 기울어진 사진을 반듯하게 돌려요.
  function rotate(canvas, radians) {
    var out = document.createElement('canvas');
    out.width = canvas.width; out.height = canvas.height;
    var g = out.getContext('2d');
    g.fillStyle = '#fff';
    g.fillRect(0, 0, out.width, out.height);
    g.translate(out.width / 2, out.height / 2);
    g.rotate(radians);
    g.drawImage(canvas, -canvas.width / 2, -canvas.height / 2);
    return out;
  }

  // 그림에서 줄마다 글자와 위치를 읽어요.
  // 한글+영문으로 한 번 읽으면 코드 글자(G, D7)를 숫자(6, 07)로 잘못 읽는 일이 많아서,
  // 코드 줄로 보이는 줄은 낱말마다 코드 글자만 허용해서 한 번 더 읽어요 (alt).
  function read(canvas, onStatus) {
    var status = onStatus || function () {};
    var first = null, second = null;
    var image = canvas;
    function close() {
      return Promise.all([first, second].map(function (w) {
        return w ? w.terminate().catch(function () {}) : null;
      }));
    }
    status('lib');
    return loadLib().then(function () {
      return Tesseract.createWorker(['kor', 'eng']);
    }).then(function (w) {
      first = w;
      status('read');
      // 먼저 기울기를 재요.
      return first.recognize(image, { rotateAuto: true });
    }).then(function (r) {
      var angle = r.data.rotateRadians || 0;
      if (Math.abs(angle) < 0.004) return r;      // 0.2도보다 덜 기울었으면 그대로
      // 반듯하게 돌린 그림으로 다시 읽어요 (글자 위치도 돌린 그림 기준이 돼요).
      image = rotate(canvas, angle);
      return first.recognize(image);
    }).then(function (r) {
      var lines = r.data.lines.map(function (l) {
        return {
          text: l.text.trim(),
          x0: l.bbox.x0, y0: l.bbox.y0, x1: l.bbox.x1, y1: l.bbox.y1,
          alt: null,
          words: l.words.map(function (w) {
            return { text: w.text, x0: w.bbox.x0, y0: w.bbox.y0, x1: w.bbox.x1, y1: w.bbox.y1 };
          })
        };
      }).filter(function (l) { return l.text.length > 0; });
      var again = lines.filter(function (l) {
        var chars = l.text.replace(/\s/g, '');
        var hangul = (chars.match(/[가-힣]/g) || []).length;
        return hangul / chars.length < 0.5 || chars.length <= 3;
      });
      var jobs = [];
      again.forEach(function (l) {
        l.alt = [];
        l.words.forEach(function (w) { jobs.push({ line: l, word: w }); });
      });
      function finish() {
        lines.forEach(function (l) { delete l.words; });
        return lines;
      }
      if (jobs.length === 0) return finish();
      status('chords');
      return Tesseract.createWorker('eng').then(function (w) {
        second = w;
        return second.setParameters({
          tessedit_char_whitelist: CHORD_CHARS,
          tessedit_pageseg_mode: '8'   // 낱말 하나로 읽기
        });
      }).then(function () {
        var pad = 5;
        return jobs.reduce(function (chain, job) {
          return chain.then(function () {
            var w = job.word, l = job.line;
            // 세로는 줄 전체 높이를 써요 (낱말 상자는 글자에 딱 붙어 있어서 너무 좁아요).
            return second.recognize(image, { rectangle: {
              left: Math.max(0, w.x0 - pad),
              top: Math.max(0, l.y0 - pad),
              width: Math.min(image.width, w.x1 + pad) - Math.max(0, w.x0 - pad),
              height: Math.min(image.height, l.y1 + pad) - Math.max(0, l.y0 - pad)
            } });
          }).then(function (r2) {
            job.line.alt.push({
              text: r2.data.text.replace(/\s/g, ''),
              first: job.word.text,
              x0: job.word.x0, x1: job.word.x1,
              confidence: r2.data.confidence
            });
          });
        }, Promise.resolve());
      }).then(finish);
    }).then(function (lines) {
      return close().then(function () { return JSON.stringify({ lines: lines }); });
    }, function (e) {
      return close().then(function () { throw e; });
    });
  }

  function readFile(file, onStatus) {
    return toCanvas(file).then(function (canvas) { return read(flatten(canvas), onStatus); });
  }

  function pick() {
    return new Promise(function (resolve) {
      var input = document.createElement('input');
      input.type = 'file';
      input.accept = 'image/*';
      input.style.display = 'none';
      document.body.appendChild(input);
      var done = false;
      function finish(value) {
        if (done) return;
        done = true;
        input.remove();
        resolve(value);
      }
      input.addEventListener('change', function () {
        finish(input.files && input.files[0] ? input.files[0] : null);
      });
      input.addEventListener('cancel', function () { finish(null); });
      input.click();
    });
  }

  return {
    supported: function () {
      return !!(window.Worker && window.WebAssembly && window.createImageBitmap);
    },
    // 그림 파일 하나를 알맞은 크기로 맞춰 읽고, 줄마다의 글자와 위치를 JSON 글로 돌려줘요.
    // onStatus: 지금 하는 일을 알려 줘요 ('lib' 준비, 'read' 글자 읽기, 'chords' 코드 다시 읽기).
    readFile: readFile,
    // 사진 고르는 창을 띄우고 읽어요. 고르지 않으면 null.
    pickAndRead: function (onStatus) {
      return pick().then(function (file) {
        return file ? readFile(file, onStatus) : null;
      });
    }
  };
})();
