document.addEventListener('DOMContentLoaded', function () {
  var form = document.getElementById('contactForm');
  if (!form) return;
  form.addEventListener('submit', async function (e) {
    e.preventDefault();
    var st = document.getElementById('cStatus');
    st.textContent = 'جاري الإرسال...';
    try {
      var r = await fetch('/contact', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: document.getElementById('cName').value,
          email: document.getElementById('cEmail').value || null,
          category: document.getElementById('cCat').value,
          message: document.getElementById('cMsg').value,
        }),
      });
      if (r.ok) {
        st.style.color = '#10B981';
        st.textContent = 'تم استلام رسالتك بنجاح! شكراً لتواصلك ❤️';
        form.reset();
      } else {
        st.style.color = '#EF4444';
        st.textContent = 'تعذر الإرسال، يرجى المحاولة عبر البريد أعلاه.';
      }
    } catch (_) {
      st.style.color = '#EF4444';
      st.textContent = 'حدث خطأ في الاتصال.';
    }
  });
});
