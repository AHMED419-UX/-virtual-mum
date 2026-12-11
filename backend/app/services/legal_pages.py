"""Standalone bilingual legal, privacy, terms, and contact web pages."""


def _wrap_legal_html(*, title: str, subtitle: str, body_html: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>{title} — Virtual Mum</title>
  <style>
    :root {{
      color-scheme: dark;
      --bg: #050817;
      --card: #121a35;
      --border: rgba(255,255,255,0.12);
      --coral: #FA8871;
      --teal: #2DD4BF;
      --text: #F8F0E6;
      --muted: #9EB0CE;
    }}
    body {{
      margin: 0;
      font-family: system-ui, -apple-system, 'Segoe UI', Roboto, Arial, sans-serif;
      background: radial-gradient(circle at top right, rgba(250,136,113,0.18), transparent 40%),
                  radial-gradient(circle at bottom left, rgba(45,212,191,0.14), transparent 45%),
                  var(--bg);
      color: var(--text);
      line-height: 1.7;
      min-height: 100vh;
    }}
    .wrap {{ max-width: 820px; margin: 0 auto; padding: 28px 18px 48px; }}
    .nav {{ display: flex; flex-wrap: wrap; gap: 12px; align-items: center; justify-content: space-between; margin-bottom: 24px; }}
    .brand {{ font-weight: 800; font-size: 20px; color: var(--text); text-decoration: none; }}
    .links {{ display: flex; gap: 14px; flex-wrap: wrap; }}
    .links a {{ color: var(--teal); text-decoration: none; font-size: 14px; font-weight: 600; }}
    .card {{
      background: rgba(18, 26, 53, 0.88);
      border: 1px solid var(--border);
      border-radius: 18px;
      padding: 24px;
      margin-bottom: 18px;
    }}
    h1 {{ margin: 0 0 6px; font-size: 26px; color: var(--coral); }}
    h2 {{ margin: 20px 0 8px; font-size: 18px; color: var(--teal); }}
    p, li {{ color: #E2E8F0; font-size: 15px; }}
    .muted {{ color: var(--muted); font-size: 13px; }}
    input, select, textarea {{
      width: 100%; box-sizing: border-box; margin-top: 6px; margin-bottom: 14px;
      background: #1C274D; color: var(--text); border: 1px solid var(--border);
      border-radius: 10px; padding: 10px 12px; font-size: 14px; font-family: inherit;
    }}
    button {{
      background: linear-gradient(90deg, #FA8871, #8B5CF6);
      color: white; border: none; border-radius: 12px; padding: 12px 22px;
      font-weight: 700; cursor: pointer; font-size: 15px;
    }}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="nav">
      <a class="brand" href="/">❤️ Virtual Mum</a>
      <div class="links">
        <a href="/">العودة للتطبيق</a>
        <a href="/privacy">سياسة الخصوصية</a>
        <a href="/terms">شروط الاستخدام</a>
        <a href="/contact">تواصل معنا</a>
      </div>
    </div>
    <div class="card">
      <h1>{title}</h1>
      <p class="muted">{subtitle}</p>
      {body_html}
    </div>
  </div>
</body>
</html>"""


def render_privacy_policy_html() -> str:
    return _wrap_legal_html(
        title="سياسة الخصوصية (Privacy Policy)",
        subtitle="آخر تحديث: ديسمبر 2026 — كيفية جمع وحماية والتحكم في بياناتك داخل Virtual Mum",
        body_html="""
<h2>1. البيانات التي نجمعها وسبب كل صلاحية</h2>
<ul>
  <li><strong>معلومات الحساب:</strong> الاسم المفضل، العمر (13 عاماً فأكثر فقط)، النوع (اختياري لتكييف أسلوب المخاطبة)، والبريد الإلكتروني في حال اختيار تسجيل الدخول عبر Google أو تفعيل تنبيهات البريد.</li>
  <li><strong>الذاكرة الشخصية والمحادثات:</strong> تُحفظ فقط عند تفعيل وضع الذاكرة لكي يتذكرك المساعد. يمكنك استخدام وضع <strong>Incognito</strong> في أي لحظة لمنع حفظ المحادثة أو استخلاص ذكريات جديدة.</li>
  <li><strong>الصور والصوت:</strong> تُرسل فقط عندما تطلب تحليل صورة أو رسالة صوتية ولا تُستخدم لانتحال أو تقييم المشاعر من تعبيرات الوجه.</li>
  <li><strong>الموقع الجغرافي (اختياري 100%):</strong> مغلق افتراضياً. لا يُطلب أو يُستخدم إلا عند موافقتك الصريحة لتفعيل زر الطوارئ (SOS) أو رادار الأصدقاء.</li>
  <li><strong>رادار الأصدقاء (Friend Radar):</strong> للبالغين <strong>18 عاماً فأكثر فقط</strong> بموافقة اختيارية. يعرض مسافة تقريبية فقط بدون إحداثيات دقيقة، ويُخفى تلقائياً ليلاً (11م – 6ص)، مع أدوات فورية للحظر والإبلاغ.</li>
</ul>
<h2>2. حماية القُصّر (أقل من 18 عاماً)</h2>
<p>لا نسمح بالتسجيل لمن هم دون 13 عاماً. المستخدمون بين 13 و17 عاماً يتطلبون إقرار موافقة ولي الأمر، وتُغلق عنهم تلقائياً ميزات رادار الأصدقاء ومشاركة الموقع الاجتماعي.</p>
<h2>3. حقوقك الكاملة في بياناتك</h2>
<ul>
  <li>حق <strong>الاطلاع والتعديل والحذف</strong> على أي ذكرى فردية في Memory Vault.</li>
  <li>حق <strong>تصدير جميع بياناتك</strong> بصيغة JSON في أي وقت.</li>
  <li>حق <strong>حذف الحساب نهائياً</strong> وإزالة كل الرسائل والذكريات والتذكيرات وسجلات الرادار فوراً.</li>
</ul>
<h2>4. التواصل للخصوصية</h2>
<p>لأي استفسار عن الخصوصية: <a href="/contact" style="color:#2DD4BF">نموذج التواصل</a> أو البريد: <a href="mailto:dfknsdfndslfjwqwp@gmail.com" style="color:#2DD4BF">dfknsdfndslfjwqwp@gmail.com</a></p>
""",
    )


def render_terms_html() -> str:
    return _wrap_legal_html(
        title="شروط الاستخدام (Terms of Service)",
        subtitle="آخر تحديث: ديسمبر 2026 — القواعد والضوابط المنظمة لاستخدام Virtual Mum",
        body_html="""
<h2>1. الأهلية والسن القانوني</h2>
<ul>
  <li>يجب أن يكون عمر المستخدم <strong>13 عاماً على الأقل</strong>.</li>
  <li>المستخدمون بين 13 و17 عاماً يلزمهم إقرار موافقة ولي الأمر، وتُحظر عليهم ميزات التعارف والقرب الجغرافي (Friend Radar).</li>
  <li>استخدام رادار الأصدقاء يقتصر على البالغين <strong>18+</strong> وبموافقة صريحة.</li>
</ul>
<h2>2. إخلاء مسؤولية طبي وطوارئ</h2>
<ul>
  <li>تطبيق Virtual Mum رفيق ذكي للإنتاجية والدعم العام، <strong>ولا يُعد بديلاً عن الطبيب أو المعالج النفسي</strong> أو أي تشخيص طبي.</li>
  <li>ميزة الاستغاثة (SOS) أداة مساعدة إضافية ولا تغني مطلقاً عن الاتصال المباشر برقم الطوارئ الرسمي في بلدك.</li>
</ul>
<h2>3. السلوك المقبول والأمان</h2>
<p>يُحظر تماماً استخدام رادار الأصدقاء في المضايقة أو التتبع أو التحرش أو انتحال الهوية. نحتفظ بحق حظر وإزالة أي حساب يسيء الاستخدام أو يتم الإبلاغ عنه.</p>
<h2>4. تغييرات الخدمة وحذف الحساب</h2>
<p>يمكنك التوقف عن استخدام التطبيق وحذف جميع بياناتك نهائياً بضغطة واحدة من إعدادات الأمان والخصوصية داخل التطبيق.</p>
""",
    )


def render_contact_html() -> str:
    return _wrap_legal_html(
        title="تواصل معنا والدعم (Contact & Safety)",
        subtitle="للدعم الفني، الإبلاغ عن إساءة، أو طلبات الخصوصية وحذف البيانات",
        body_html="""
<p>البريد المباشر للدعم والأمان: <a href="mailto:dfknsdfndslfjwqwp@gmail.com" style="color:#2DD4BF">dfknsdfndslfjwqwp@gmail.com</a></p>
<form id="contactForm">
  <label>الاسم</label>
  <input id="cName" required maxlength="100" placeholder="اسمك" />
  <label>البريد الإلكتروني للرد</label>
  <input id="cEmail" type="email" maxlength="254" placeholder="name@example.com" />
  <label>نوع الطلب</label>
  <select id="cCat">
    <option value="support">دعم فني / استفسار عام</option>
    <option value="privacy">طلب خصوصية / بيانات</option>
    <option value="abuse_report">الإبلاغ عن إساءة أو مستخدم</option>
    <option value="feedback">اقتراح تطوير</option>
  </select>
  <label>الرسالة</label>
  <textarea id="cMsg" rows="4" required minlength="5" maxlength="3000" placeholder="اكتب تفاصيل رسالتك هنا..."></textarea>
  <button type="submit">إرسال الرسالة</button>
  <p id="cStatus" class="muted" style="margin-top:12px"></p>
</form>
<script>
document.getElementById('contactForm').addEventListener('submit', async function(e) {
  e.preventDefault();
  var st = document.getElementById('cStatus');
  st.textContent = 'جاري الإرسال...';
  try {
    var r = await fetch('/contact', {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({
        name: document.getElementById('cName').value,
        email: document.getElementById('cEmail').value || null,
        category: document.getElementById('cCat').value,
        message: document.getElementById('cMsg').value
      })
    });
    if (r.ok) {
      st.style.color = '#2DD4BF';
      st.textContent = 'تم استلام رسالتك بنجاح! شكراً لتواصلك ❤️';
      document.getElementById('contactForm').reset();
    } else {
      st.style.color = '#EF4444';
      st.textContent = 'تعذر الإرسال، يرجى المحاولة عبر البريد أعلاه.';
    }
  } catch (err) {
    st.style.color = '#EF4444';
    st.textContent = 'حدث خطأ في الاتصال.';
  }
});
</script>
""",
    )
