// 여주린노 연습 모드: 메트로놈 소리와 마이크.
// 박자는 브라우저의 소리 시계(AudioContext)로 미리 예약해서, 화면이 버벅여도 흔들리지 않아요.
// 소리 분석(코드·박자 판정)은 Dart 쪽(lib/practice/)에서 하고, 여기서는 소리를 내고 듣기만 해요.
window.yjPractice = (function () {
  var ctx = null;
  var bpm = 90, beatsPerBar = 4, sound = true;
  var running = false, run = 0;      // run: 멈췄다 다시 켤 때 옛 예약을 무시하려는 번호
  var timer = null, nextTime = 0, beat = 0, onBeat = null;

  var micStream = null, micSource = null, analyser = null, buf = null;
  var lastReadTime = 0;
  var testNodes = [];

  var LOOKAHEAD = 0.12;   // 몇 초 앞까지 미리 예약할지
  var TICK_MS = 25;       // 예약을 확인하는 간격
  var WINDOW = 16384;     // 마이크에서 한 번에 읽는 샘플 수 (약 0.35초)

  function getCtx() {
    if (!ctx) {
      var C = window.AudioContext || window.webkitAudioContext;
      if (!C) return null;
      ctx = new C();
    }
    if (ctx.state === 'suspended') ctx.resume();
    return ctx;
  }

  function click(time, accent) {
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    // 기타 소리를 분석하는 대역(2000Hz 아래) 밖의 높은 소리로 쳐요. 스피커에서 나온
    // 메트로놈이 마이크로 들어가도 코드·박자 판정에 섞이지 않게 하려는 거예요.
    // (lib/practice/dsp/ 의 Chroma.maxHz, OnsetDetector.cutoffHz 와 짝이에요.)
    osc.frequency.value = accent ? 3520 : 2637;   // 첫 박은 더 높은 소리
    gain.gain.setValueAtTime(0.0001, time);
    gain.gain.exponentialRampToValueAtTime(accent ? 0.5 : 0.3, time + 0.002);
    gain.gain.exponentialRampToValueAtTime(0.0001, time + 0.05);
    osc.connect(gain).connect(ctx.destination);
    osc.start(time);
    osc.stop(time + 0.06);
  }

  function schedule() {
    if (!running) return;
    while (nextTime < ctx.currentTime + LOOKAHEAD) {
      (function (i, t, myRun) {
        if (sound) click(t, i % beatsPerBar === 0);
        setTimeout(function () {
          if (running && run === myRun && onBeat) onBeat(i, t);
        }, Math.max(0, (t - ctx.currentTime) * 1000));
      })(beat, nextTime, run);
      nextTime += 60 / bpm;   // 빠르기를 바꾸면 다음 박부터 바로 반영
      beat++;
    }
  }

  function ensureAnalyser() {
    if (!analyser) {
      analyser = ctx.createAnalyser();
      analyser.fftSize = WINDOW;
      buf = new Float32Array(WINDOW);
    }
    return analyser;
  }

  return {
    supported: function () {
      return !!(window.AudioContext || window.webkitAudioContext);
    },
    now: function () { return ctx ? ctx.currentTime : 0; },
    latency: function () {
      if (!ctx) return 0;
      return (ctx.baseLatency || 0) + (ctx.outputLatency || 0);
    },
    sampleRate: function () { return ctx ? ctx.sampleRate : 44100; },

    start: function (newBpm, newBeatsPerBar, newSound, callback) {
      if (!getCtx()) return;
      this.stop();
      bpm = newBpm; beatsPerBar = newBeatsPerBar; sound = newSound;
      onBeat = callback;
      running = true; run++;
      beat = 0;
      nextTime = ctx.currentTime + 0.15;
      schedule();
      timer = setInterval(schedule, TICK_MS);
    },
    setBpm: function (v) { bpm = v; },
    setBeatsPerBar: function (v) { beatsPerBar = v; },
    setSound: function (v) { sound = v; },
    stop: function () {
      running = false;
      if (timer) { clearInterval(timer); timer = null; }
      onBeat = null;
    },

    // 마이크 켜기. 'ok' | 'denied' | 'unsupported' | 'error'
    startMic: async function () {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) return 'unsupported';
      if (!getCtx()) return 'unsupported';
      if (micSource) return 'ok';
      try {
        // 기타 소리가 깎이지 않게 통화용 보정은 꺼요.
        micStream = await navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false }
        });
      } catch (e) {
        var name = e && e.name;
        return (name === 'NotAllowedError' || name === 'SecurityError') ? 'denied' : 'error';
      }
      micSource = ctx.createMediaStreamSource(micStream);
      micSource.connect(ensureAnalyser());   // 스피커로는 내보내지 않아요
      return 'ok';
    },
    stopMic: function () {
      if (micSource) { try { micSource.disconnect(); } catch (e) {} micSource = null; }
      if (micStream) { micStream.getTracks().forEach(function (t) { t.stop(); }); micStream = null; }
    },

    // 가장 최근 소리. 마이크(또는 시험용 소리)가 꺼져 있으면 null.
    read: function () {
      if (!analyser || (!micSource && testNodes.length === 0)) return null;
      analyser.getFloatTimeDomainData(buf);
      lastReadTime = ctx.currentTime;
      return buf;
    },
    readTime: function () { return lastReadTime; },

    // 개발용: 마이크 대신 합성한 기타 비슷한 소리를 넣어 판정을 시험해요.
    // freqs: 줄마다의 주파수(Hz). 돌려주는 값: 소리가 시작된 시각.
    testStrum: function (freqs, at) {
      if (!getCtx()) return 0;
      var a = ensureAnalyser();
      var t = at || ctx.currentTime + 0.02;
      freqs.forEach(function (f) {
        var osc = ctx.createOscillator();
        var gain = ctx.createGain();
        osc.type = 'sawtooth';
        osc.frequency.value = f;
        gain.gain.setValueAtTime(0.0001, t);
        gain.gain.exponentialRampToValueAtTime(0.12, t + 0.004);
        gain.gain.exponentialRampToValueAtTime(0.001, t + 1.6);
        var lp = ctx.createBiquadFilter();
        lp.type = 'lowpass'; lp.frequency.value = 2500;
        osc.connect(lp).connect(gain).connect(a);
        osc.start(t); osc.stop(t + 1.7);
        testNodes.push(osc);
        osc.onended = function () {
          var k = testNodes.indexOf(osc);
          if (k >= 0) testNodes.splice(k, 1);
        };
      });
      return t;
    }
  };
})();
