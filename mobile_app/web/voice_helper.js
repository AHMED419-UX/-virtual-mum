(function() {
  var recorder = null;
  var activeStream = null;
  var chunks = [];

  function pickAudioMime() {
    if (typeof MediaRecorder === 'undefined' || !MediaRecorder.isTypeSupported) {
      return '';
    }
    var candidates = [
      'audio/webm;codecs=opus',
      'audio/webm',
      'audio/mp4',
      'audio/ogg;codecs=opus'
    ];
    for (var i = 0; i < candidates.length; i++) {
      if (MediaRecorder.isTypeSupported(candidates[i])) return candidates[i];
    }
    return '';
  }

  function releaseTracks() {
    if (activeStream) {
      try {
        activeStream.getTracks().forEach(function(t) { t.stop(); });
      } catch (e) {}
      activeStream = null;
    }
  }

  window.vmStartRecording = async function() {
    try {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        return 'ERR:المتصفح لا يدعم تسجيل الصوت';
      }
      if (typeof MediaRecorder === 'undefined') {
        return 'ERR:MediaRecorder غير مدعوم في هذا المتصفح';
      }
      releaseTracks();
      chunks = [];
      activeStream = await navigator.mediaDevices.getUserMedia({ audio: true });
      var mime = pickAudioMime();
      recorder = mime ? new MediaRecorder(activeStream, { mimeType: mime }) : new MediaRecorder(activeStream);
      recorder.ondataavailable = function(e) {
        if (e.data && e.data.size > 0) chunks.push(e.data);
      };
      recorder.start(200);
      return 'OK';
    } catch (e) {
      releaseTracks();
      return 'ERR:' + (e && e.message ? e.message : String(e));
    }
  };

  window.vmStopRecording = function() {
    return new Promise(function(resolve) {
      if (!recorder || recorder.state === 'inactive') {
        releaseTracks();
        resolve(null);
        return;
      }
      var rec = recorder;
      rec.onstop = function() {
        try {
          var rawMime = rec.mimeType || 'audio/webm';
          var cleanMime = rawMime.split(';')[0].trim() || 'audio/webm';
          var blob = new Blob(chunks, { type: cleanMime });
          chunks = [];
          recorder = null;
          releaseTracks();
          if (!blob || blob.size === 0) {
            resolve(null);
            return;
          }
          var reader = new FileReader();
          reader.onloadend = function() {
            var res = reader.result || '';
            var comma = String(res).indexOf(',');
            var b64 = comma >= 0 ? String(res).slice(comma + 1) : '';
            resolve(b64 ? JSON.stringify({ base64: b64, mimeType: cleanMime }) : null);
          };
          reader.onerror = function() { resolve(null); };
          reader.readAsDataURL(blob);
        } catch (e) {
          releaseTracks();
          resolve(null);
        }
      };
      try {
        rec.stop();
      } catch (e) {
        releaseTracks();
        resolve(null);
      }
    });
  };

  window.vmCancelRecording = function() {
    try {
      if (recorder && recorder.state !== 'inactive') {
        recorder.onstop = null;
        recorder.stop();
      }
    } catch (e) {}
    recorder = null;
    chunks = [];
    releaseTracks();
  };

  var activeAudioEl = null;
  var activeAudioUrl = null;

  function releaseAudioEl() {
    if (activeAudioEl) {
      try {
        activeAudioEl.onended = null;
        activeAudioEl.onerror = null;
        activeAudioEl.pause();
      } catch (e) {}
      activeAudioEl = null;
    }
    if (activeAudioUrl) {
      try { URL.revokeObjectURL(activeAudioUrl); } catch (e) {}
      activeAudioUrl = null;
    }
  }

  function scoreVoiceCandidate(v, prefix, targetGender) {
    var lang = String(v.lang || '').toLowerCase();
    if (lang.indexOf(prefix) !== 0) return -1;
    var score = 10;
    if (lang === 'ar-eg' || lang === 'en-us') score += 5;
    var name = String(v.name || '').toLowerCase();
    var maleHints = ['male', 'guy', 'david', 'mark', 'shakir', 'naayf', 'hamed', 'tariq', 'hamdan', 'basil', 'omar', 'ismail', 'rami'];
    var femaleHints = ['female', 'woman', 'salma', 'hoda', 'laila', 'fatima', 'noura', 'rana', 'amira', 'zira', 'aria', 'jenny', 'samantha', 'zariyah', 'nouf'];
    var wantsMale = targetGender === 'male';
    var hitTarget = (wantsMale ? maleHints : femaleHints).some(function(h) { return name.indexOf(h) >= 0; });
    var hitOther = (wantsMale ? femaleHints : maleHints).some(function(h) { return name.indexOf(h) >= 0; });
    if (hitTarget) score += 20;
    if (hitOther) score -= 12;
    if (name.indexOf('natural') >= 0 || name.indexOf('online') >= 0 || name.indexOf('google') >= 0) score += 6;
    return score;
  }

  window.vmPlayAudioBase64 = function(b64, mimeType, onEndedCb) {
    try {
      window.vmStopSpeaking();
      var binStr = atob(String(b64 || ''));
      var bytes = new Uint8Array(binStr.length);
      for (var i = 0; i < binStr.length; i++) {
        bytes[i] = binStr.charCodeAt(i);
      }
      var blob = new Blob([bytes], { type: mimeType || 'audio/wav' });
      var url = URL.createObjectURL(blob);
      var audio = new Audio(url);
      activeAudioEl = audio;
      activeAudioUrl = url;
      audio.onended = function() {
        releaseAudioEl();
        if (typeof onEndedCb === 'function') { try { onEndedCb(); } catch (e) {} }
      };
      audio.onerror = function() {
        releaseAudioEl();
        if (typeof onEndedCb === 'function') { try { onEndedCb(); } catch (e) {} }
      };
      var playPromise = audio.play();
      if (playPromise && typeof playPromise.catch === 'function') {
        playPromise.catch(function() {
          releaseAudioEl();
          if (typeof onEndedCb === 'function') { try { onEndedCb(); } catch (e) {} }
        });
      }
      return 'OK';
    } catch (e) {
      releaseAudioEl();
      return 'ERR:' + (e && e.message ? e.message : String(e));
    }
  };

  // Pre-warm Web Speech API voices so the first "استمع للرد" click speaks immediately.
  try {
    if ('speechSynthesis' in window && window.speechSynthesis.getVoices) {
      window.speechSynthesis.getVoices();
      if (typeof window.speechSynthesis.addEventListener === 'function') {
        window.speechSynthesis.addEventListener('voiceschanged', function() {
          try { window.speechSynthesis.getVoices(); } catch (e) {}
        });
      }
    }
  } catch (e) {}

  window.vmSpeakText = function(text, preferredLang, voiceGender, onEndedCb) {
    try {
      if (!('speechSynthesis' in window) || typeof SpeechSynthesisUtterance === 'undefined') {
        return 'ERR:النطق الصوتي غير مدعوم في هذا المتصفح';
      }
      window.vmStopSpeaking();
      var clean = String(text || '').replace(/[*_`~#>\[\]]+/g, ' ').replace(/\s+/g, ' ').trim();
      if (!clean) return 'OK';
      var utter = new SpeechSynthesisUtterance(clean);
      var hasArabic = /[\u0600-\u06FF]/.test(clean);
      var lang = preferredLang || (hasArabic ? 'ar-EG' : 'en-US');
      var wantsMale = voiceGender === 'male';
      utter.lang = lang;
      var voices = window.speechSynthesis.getVoices ? window.speechSynthesis.getVoices() : [];
      if (voices && voices.length) {
        var prefix = hasArabic ? 'ar' : 'en';
        var bestVoice = null;
        var bestScore = -1;
        for (var i = 0; i < voices.length; i++) {
          var s = scoreVoiceCandidate(voices[i], prefix, wantsMale ? 'male' : 'female');
          if (s > bestScore) {
            bestScore = s;
            bestVoice = voices[i];
          }
        }
        if (bestVoice) utter.voice = bestVoice;
      }
      utter.pitch = wantsMale ? 0.82 : 1.10;
      utter.rate = wantsMale ? 0.98 : 1.02;
      utter.onend = function() {
        if (typeof onEndedCb === 'function') { try { onEndedCb(); } catch (e) {} }
      };
      utter.onerror = function() {
        if (typeof onEndedCb === 'function') { try { onEndedCb(); } catch (e) {} }
      };
      window.speechSynthesis.speak(utter);
      return 'OK';
    } catch (e) {
      return 'ERR:' + (e && e.message ? e.message : String(e));
    }
  };

  window.vmStopSpeaking = function() {
    releaseAudioEl();
    try {
      if ('speechSynthesis' in window &&
          (window.speechSynthesis.speaking || window.speechSynthesis.pending)) {
        window.speechSynthesis.cancel();
      }
    } catch (e) {}
  };

  window.vmDownloadTextFile = function(filename, content) {
    try {
      var blob = new Blob([content], { type: 'application/json;charset=utf-8' });
      var url = URL.createObjectURL(blob);
      var a = document.createElement('a');
      a.href = url;
      a.download = filename;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      setTimeout(function() { URL.revokeObjectURL(url); }, 1000);
      return true;
    } catch (e) {
      return false;
    }
  };
})();
