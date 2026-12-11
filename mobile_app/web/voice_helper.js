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

  window.vmSpeakText = function(text, preferredLang) {
    try {
      if (!('speechSynthesis' in window) || typeof SpeechSynthesisUtterance === 'undefined') {
        return 'ERR:النطق الصوتي غير مدعوم في هذا المتصفح';
      }
      window.speechSynthesis.cancel();
      var clean = String(text || '').trim();
      if (!clean) return 'OK';
      var utter = new SpeechSynthesisUtterance(clean);
      var hasArabic = /[\u0600-\u06FF]/.test(clean);
      var lang = preferredLang || (hasArabic ? 'ar-EG' : 'en-US');
      utter.lang = lang;
      var voices = window.speechSynthesis.getVoices ? window.speechSynthesis.getVoices() : [];
      if (voices && voices.length) {
        var prefix = hasArabic ? 'ar' : 'en';
        var matched = voices.find(function(v) { return (v.lang || '').toLowerCase().indexOf(prefix) === 0; });
        if (matched) utter.voice = matched;
      }
      utter.rate = 1.0;
      window.speechSynthesis.speak(utter);
      return 'OK';
    } catch (e) {
      return 'ERR:' + (e && e.message ? e.message : String(e));
    }
  };

  window.vmStopSpeaking = function() {
    try {
      if ('speechSynthesis' in window) window.speechSynthesis.cancel();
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
