window.vmCompressImageBase64 = function(base64Input, mimeType, maxDim, quality) {
  return new Promise(function(resolve) {
    try {
      var img = new Image();
      img.onload = function() {
        var w = img.naturalWidth || img.width;
        var h = img.naturalHeight || img.height;
        if (!w || !h) {
          resolve(null);
          return;
        }
        if (w > maxDim || h > maxDim) {
          if (w >= h) {
            h = Math.max(1, Math.round((h * maxDim) / w));
            w = maxDim;
          } else {
            w = Math.max(1, Math.round((w * maxDim) / h));
            h = maxDim;
          }
        }
        var canvas = document.createElement('canvas');
        canvas.width = w;
        canvas.height = h;
        var ctx = canvas.getContext('2d');
        if (!ctx) {
          resolve(null);
          return;
        }
        ctx.fillStyle = '#FFFFFF';
        ctx.fillRect(0, 0, w, h);
        ctx.drawImage(img, 0, 0, w, h);
        var outUrl = canvas.toDataURL('image/jpeg', quality || 0.82);
        var comma = outUrl.indexOf(',');
        resolve(comma >= 0 ? outUrl.slice(comma + 1) : null);
      };
      img.onerror = function() { resolve(null); };
      img.src = 'data:' + (mimeType || 'image/jpeg') + ';base64,' + base64Input;
    } catch (e) {
      resolve(null);
    }
  });
};
