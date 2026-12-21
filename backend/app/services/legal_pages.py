"""Standalone semantic SEO legal, privacy, terms, and contact web pages."""


def _wrap_legal_html(
    *,
    title: str,
    subtitle: str,
    description: str,
    canonical_path: str,
    body_html: str,
    extra_scripts: str = "",
) -> str:
    canonical_url = f"https://virtual-mum.vercel.app{canonical_path}"
    return f"""<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>{title} — Virtual Mum</title>
  <meta name="description" content="{description}" />
  <meta name="robots" content="index, follow" />
  <link rel="canonical" href="{canonical_url}" />
  <meta property="og:type" content="website" />
  <meta property="og:title" content="{title} — Virtual Mum" />
  <meta property="og:description" content="{description}" />
  <meta property="og:url" content="{canonical_url}" />
  <meta property="og:image" content="https://virtual-mum.vercel.app/og-preview.jpg" />
  <link rel="icon" type="image/png" href="/favicon.png" />
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Amiri:wght@700&family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans+Arabic:wght@400;500;600;700&display=swap" />
  <link rel="stylesheet" href="/landing.css" />
  <script src="/landing.js" defer></script>{extra_scripts}
</head>
<body>
  <header class="vm-header">
    <div id="vmScrollProgress" class="vm-scroll-progress" aria-hidden="true"></div>
    <div class="vm-nav-wrap">
      <a class="vm-brand" href="/"><span class="vm-monogram" aria-hidden="true"></span><span>Virtual Mum</span></a>
      <nav class="vm-nav-links" aria-label="التنقل الرئيسي">
        <a href="/">الرئيسية</a>
        <a href="/features">المزايا</a>
        <a href="/adaptive-personality">تطور الشخصية</a>
        <a href="/privacy">سياسة الخصوصية</a>
        <a href="/terms">شروط الاستخدام</a>
        <a href="/contact">تواصل معنا</a>
      </nav>
      <div class="vm-nav-actions">
        <button id="vmThemeToggle" class="vm-btn-theme" type="button" aria-pressed="false">☀️ ورقي</button>
        <a class="vm-btn-primary vm-btn-sm" href="/app/" data-cta-placement="legal_header">ابدأ المحادثة</a>
      </div>
    </div>
  </header>
  <main class="vm-container vm-section" style="border-bottom:none">
    <article class="vm-card">
      <h1 style="margin-top:0;font-family:var(--font-display);color:var(--accent)">{title}</h1>
      <p style="color:var(--text-secondary);font-size:0.95rem">{subtitle}</p>
      {body_html}
    </article>
  </main>
  <footer class="vm-footer">
    <div class="vm-container vm-footer-flex">
      <div class="vm-mono">© 2026 VIRTUAL MUM</div>
      <div class="vm-footer-links">
        <a href="/">الرئيسية</a>
        <a href="/features">المزايا</a>
        <a href="/adaptive-personality">تطور الشخصية</a>
        <a href="/privacy">سياسة الخصوصية</a>
        <a href="/terms">شروط الاستخدام</a>
        <a href="/contact">تواصل معنا</a>
      </div>
    </div>
  </footer>
</body>
</html>"""


def render_privacy_policy_html() -> str:
    return _wrap_legal_html(
        title="سياسة الخصوصية",
        subtitle="آخر تحديث: ديسمبر 2026 — كيفية جمع وحماية والتحكم في بياناتك داخل Virtual Mum",
        description="سياسة الخصوصية لتطبيق Virtual Mum: ما البيانات التي يتم حفظها، استخدامها، وحقوق التعديل والحذف والتصدير واختيارية الموقع.",
        canonical_path="/privacy",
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
<p>لأي استفسار عن الخصوصية: <a href="/contact">نموذج التواصل</a> أو البريد: <a href="mailto:support@virtualmum.app">support@virtualmum.app</a></p>
""",
    )


def render_terms_html() -> str:
    return _wrap_legal_html(
        title="شروط الاستخدام",
        subtitle="آخر تحديث: ديسمبر 2026 — القواعد والضوابط المنظمة لاستخدام Virtual Mum",
        description="شروط الاستخدام والأهلية القانونية وقواعد الأمان في تطبيق Virtual Mum.",
        canonical_path="/terms",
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
        title="تواصل معنا والدعم",
        subtitle="للدعم الفني، الإبلاغ عن إساءة، أو طلبات الخصوصية وحذف البيانات",
        description="تواصل مع فريق Virtual Mum للدعم الفني، البلاغات، أو طلبات الخصوصية وحذف البيانات.",
        canonical_path="/contact",
        extra_scripts='\n  <script src="/contact.js" defer></script>',
        body_html="""
<style>
  .vm-form label { display: block; font-weight: 700; margin-top: 12px; }
  .vm-form input, .vm-form select, .vm-form textarea {
    width: 100%; box-sizing: border-box; margin-top: 6px; margin-bottom: 10px;
    background: var(--card-alt); color: var(--text); border: 1px solid var(--border);
    border-radius: 12px; padding: 11px 14px; font-size: 0.95rem; font-family: inherit;
  }
  .vm-form button {
    background: var(--cta-bg); color: var(--cta-text); border: none; border-radius: 999px;
    padding: 12px 24px; font-weight: 800; cursor: pointer; font-size: 0.96rem; margin-top: 6px;
  }
</style>
<p>البريد المباشر للدعم والأمان: <a href="mailto:support@virtualmum.app">support@virtualmum.app</a></p>
<form id="contactForm" class="vm-form">
  <label for="cName">الاسم</label>
  <input id="cName" required maxlength="100" placeholder="اسمك" />
  <label for="cEmail">البريد الإلكتروني للرد</label>
  <input id="cEmail" type="email" maxlength="254" placeholder="name@example.com" />
  <label for="cCat">نوع الطلب</label>
  <select id="cCat">
    <option value="support">دعم فني / استفسار عام</option>
    <option value="privacy">طلب خصوصية / بيانات</option>
    <option value="abuse_report">الإبلاغ عن إساءة أو مستخدم</option>
    <option value="feedback">اقتراح تطوير</option>
  </select>
  <label for="cMsg">الرسالة</label>
  <textarea id="cMsg" rows="4" required minlength="5" maxlength="3000" placeholder="اكتب تفاصيل رسالتك هنا..."></textarea>
  <button type="submit">إرسال الرسالة</button>
  <p id="cStatus" style="margin-top:12px;color:var(--text-muted)"></p>
</form>
""",
    )
