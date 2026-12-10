# Virtual Mum — Your Personal AI Life Companion

> تطبيق لا يكتفي بتذكيرك بما عليك فعله، بل يتذكرك أنت أيضًا. ❤️

مشروع **Virtual Mum** يجمع بين:
1. **AI Chat & Smart Reminders** (`Done` / `Pass` / `Snooze` + متابعة ذكية عند التسويف)
2. **Adaptive Personality** (تطور أسلوب التواصل تدريجيًا عبر ملف سمات مضبوط `traits_json`)
3. **Personal Memory Vault** (استرجاع دلالي بالمتجهات عبر Gemini Embeddings + تحكم كامل للمستخدم + Incognito Mode)
4. **Emotional Support Guardrails** (دعم معنوي عام مع منع التشخيص الطبي وتوجيه فوري لخطوط الدعم عند الأزمات)
5. **Image & Voice Understanding** (تحليل الصور والصوت عبر Gemini Multimodal مع حظر استنتاج المشاعر من تعبيرات الوجه)
6. **Hybrid Emergency SOS** (ضغطة مطولة + GPS بموافقة المستخدم + جهات اتصال + أقرب مستشفيات + Fallback عبر SMS واتصال مباشر)
7. **Privacy-First Friend Radar** (اكتشاف القريبين بمسافة تقريبية `~500m` فقط + طلبات صداقة + مشاركة موقع مؤقتة بموافقة الطرفين + أهداف يومية)

---

## هيكل المشروع (Project Structure)

```text
virtual_mum/
├── README.md
├── backend/
│   ├── app/
│   │   ├── config.py
│   │   ├── database.py           # حفظ حقيقي (SQLite + بحث تشابه دلالي للذكريات)
│   │   ├── gemini_service.py     # التكامل الفعلي مع google-genai (Interactions API + Tools + Embeddings)
│   │   ├── main.py               # FastAPI REST API
│   │   ├── models.py             # Pydantic Schemas
│   │   ├── safety.py             # ضوابط الدعم النفسي وكشف الأزمات
│   │   └── services/
│   │       ├── chat_service.py
│   │       ├── radar_service.py
│   │       └── sos_service.py
│   ├── tests/
│   │   └── test_api.py           # اختبارات شاملة لجميع الأنظمة
│   ├── schema_supabase.sql       # سكيما PostgreSQL + pgvector + PostGIS للإنتاج على Supabase
│   ├── requirements.txt
│   ├── run_server.py
│   └── .env.example
└── mobile_app/                   # تطبيق Flutter متعدد المنصات
    ├── lib/
    │   ├── core/
    │   │   ├── api/api_client.dart
    │   │   ├── models/models.dart
    │   │   ├── services/notification_service.dart
    │   │   └── theme/app_theme.dart
    │   └── features/
    │       ├── onboarding/onboarding_screen.dart
    │       ├── chat/chat_screen.dart
    │       ├── reminders/reminders_screen.dart
    │       ├── memory_vault/memory_vault_screen.dart
    │       └── safety_social/safety_social_screen.dart
    └── test/widget_test.dart
```

---

## 1. تشغيل الـ Backend (FastAPI + Gemini API + Real Persistence)

1. انسخ ملف البيئة وأضف مفتاح **Gemini API** الخاص بك:
   ```powershell
   cd "c:\Users\Ahmed\Downloads\New folder (3)\virtual_mum\backend"
   Copy-Item .env.example .env
   # افتح .env وضع قيمة GEMINI_API_KEY الحقيقية
   ```
2. شغّل السيرفر محليًا (على المنفذ `8000`):
   ```powershell
   python run_server.py
   ```
   سيعمل التوثيق التفاعلي للـ API على: `http://127.0.0.1:8000/docs`

3. تشغيل اختبارات الـ Backend:
   ```powershell
   python -m pytest -v tests/test_api.py
   ```

---

## 2. تشغيل تطبيق Flutter (`mobile_app`)

1. تأكد من تشغيل الـ Backend أولاً.
   - على **Android Emulator**: عنوان السيرفر الافتراضي في التطبيق مضبوط تلقائيًا ليكون `http://10.0.2.2:8000` (ويمكن تعديله من شاشة التسجيل أو الإعدادات إلى `http://127.0.0.1:8000` أو IP الجهاز على نفس الشبكة).
2. شغّل التطبيق:
   ```powershell
   cd "c:\Users\Ahmed\Downloads\New folder (3)\virtual_mum\mobile_app"
   flutter pub get
   flutter run
   ```
3. للتحقق من سلامة الكود والاختبارات:
   ```powershell
   flutter analyze
   flutter test
   ```
