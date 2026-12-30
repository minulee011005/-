// 여주린노: 음원 파일을 골라서 소리 데이터로 풀어요 (음원에서 코드 뽑기).
// 파일은 이 브라우저 안에서만 읽고, 어디에도 올리지 않아요.
// 분석은 Dart 쪽(lib/transcribe/)에서 해요.
window.yjAudioFile = (function () {
  var RATE = 44100;          // 분석에 쓰는 샘플레이트 (기기와 상관없이 같게)
  var MAX_SECONDS = 600;     // 너무 긴 파일은 앞 10분만

  function decode(file) {
    return file.arrayBuffer().then(function (data) {
      var C = window.OfflineAudioContext || window.webkitOfflineAudioContext;
      var ctx = new C(1, 1, RATE);
      return new Promise(function (resolve, reject) {
        // 옛 사파리는 콜백 방식만 돼서 둘 다 받아요.
        var p = ctx.decodeAudioData(data, resolve, reject);
        if (p && p.then) p.then(resolve, reject);
      });
    }).then(function (audio) {
      var length = Math.min(audio.length, MAX_SECONDS * audio.sampleRate);
      var mono = new Float32Array(length);
      for (var c = 0; c < audio.numberOfChannels; c++) {
        var ch = audio.getChannelData(c);
        for (var i = 0; i < length; i++) mono[i] += ch[i] / audio.numberOfChannels;
      }
      return { samples: mono, sampleRate: audio.sampleRate, name: file.name };
    });
  }

  return {
    supported: function () {
      return !!(window.OfflineAudioContext || window.webkitOfflineAudioContext);
    },
    // 파일 고르는 창을 띄워요. 고르지 않고 닫으면 null, 못 읽는 파일이면 실패.
    pick: function () {
      return new Promise(function (resolve, reject) {
        var input = document.createElement('input');
        input.type = 'file';
        input.accept = 'audio/*,.mp3,.m4a,.wav,.ogg,.flac';
        input.style.display = 'none';
        document.body.appendChild(input);
        var done = false;
        function finish(fn, value) {
          if (done) return;
          done = true;
          input.remove();
          fn(value);
        }
        input.addEventListener('change', function () {
          var file = input.files && input.files[0];
          if (!file) return finish(resolve, null);
          decode(file).then(
            function (r) { finish(resolve, r); },
            function (e) { finish(reject, e); });
        });
        input.addEventListener('cancel', function () { finish(resolve, null); });
        input.click();
      });
    }
  };
})();
