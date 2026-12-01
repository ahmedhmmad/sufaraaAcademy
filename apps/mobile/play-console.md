# Google Play Console draft

## Main store listing

**Primary language** Arabic · **Translation** English · **App category** Education · **Contact email** `Sufaraalqran@gmail.com` · **Website** `https://sufaraaalquran.com`

**Privacy policy** `https://app.sufaraaalquran.com/privacy` (also available through `https://sufaraaalquran.com/privacy`). **Account and data deletion information** `https://app.sufaraaalquran.com/delete-account`.

**Graphics** Use the 512 × 512 icon and the two 1024 × 500 feature graphics in `dist/store-graphics/`. Add four phone captures from the demo teacher session: home, attendance, memorization, and reports. Keep account and student information fictional, and frame the actual screens with the academy colours and Tajawal.

**Verified current bundle** `dist/sufaraa-teacher-1.3.6.aab` (SHA-256 `dce5d3b7e7327db4d38b73026ec6d2e5da1fbbe2fb9ac9ec4f85a579414ed20d`), version `1.3.6+5014`, signed with the upload key (certificate SHA-256 `bd2752c6…6e06`). It replaces 1.3.2+5010 to 1.3.5+5013 if those were never uploaded. If one of them is already in the Console, upload 1.3.6 as an update. Package `com.sufaraaalquran.app`, target API 36. The merged manifest requests `android.permission.INTERNET` and the app-scoped AndroidX signature permission `com.sufaraaalquran.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. Approved for the Production draft (D193). The Play Console upload is pending.

### العربية

**اسم التطبيق**

سفراء القرآن

**وصف قصير**

سجّل حضور الطلاب وتسميعهم، وتابع التقارير والمزامنة لمعلّمي الأكاديمية.

**وصف كامل**

تطبيق سفراء القرآن لمعلّمي أكاديمية سفراء القرآن. افتح حلقاتك، وسجّل حضور الطلاب وحفظهم ومراجعتهم، وتابع تقدّمهم من هاتفك.

• سجّل الحضور والغياب والتسميع للحلقة.
• راجع سجلات الطلاب والتقارير المتاحة لصلاحياتك، ونزّل التقارير لحفظها.
• شارك صورة تقرير الحلقة اليومي من هاتفك.
• واصل تسجيل الحضور والتسميع عند انقطاع الإنترنت. تُحفظ العمليات على الجهاز وتُرسل عند عودة الاتصال. ويمكنك مراجعة حالتها من شاشة المزامنة.

تُنشئ الأكاديمية حسابات الطاقم. سجّل الدخول بالبيانات التي تسلّمتها من الأكاديمية، وغيّر كلمة المرور عند أول استخدام.

**ملاحظات الإصدار**

الإصدار الأول على Google Play. سجّل حضور الطلاب وتسميعهم ومراجعتهم، ونزّل التقارير وشارك صورة تقرير الحلقة اليومي. تُرسل العمليات عند عودة الاتصال.

إن رُفع 1.3.6 تحديثاً لإصدار سابق في المتجر: التثبيت من سورة/آية إلى سورة/آية والبداية بعد آخر تثبيت، وتنبيه عند تداخل نطاق الحفظ أو المراجعة أو التثبيت مع عمل سابق، ورسالة أوضح عند رفض الموضع، والإلغاء يعيد البداية المقترحة، وعرض أدق لتنسيق الكتب.

### English

**App name**

Sufaraa Al-Quran

**Short description**

Record attendance and Quran memorization, work offline, and download reports.

**Full description**

Sufaraa Al-Quran is the app for teachers at Sufaraa Al-Quran Academy. Open your assigned circles, record attendance and Quran memorization, and follow each student’s progress from your phone.

• Record attendance, memorization and revision for your circles.
• View student records and download the reports available to your role.
• Share an image of your daily circle report from your phone.
• Keep recording attendance and memorization when your connection drops. The app saves your entries on the device and sends them when you reconnect. Open Sync to check their status.

The academy creates staff accounts. Sign in with the credentials issued by the academy and change your password at first sign-in.

**Release notes**

First Google Play release. Record attendance, memorization and revision, download reports, share an image of the daily circle report, and sync entries when you reconnect.

## Data safety

**Core form** Data collected → Yes. Encrypted in transit → Yes, based on the production HTTPS configuration and subject to checking the final bundle endpoints. Advertising → No.

For the rows below, mark **collected**, **not ephemeral** and **app functionality** where sent to the academy. Use the additional purposes only when shown. Mark optional only if users can actively opt out and still use the app. Confirm exact form labels in Play Console.

| Play data type | What the app handles | Required or optional / additional purpose |
|---|---|---|
| Personal info → Name, Phone number, Other info | Staff/student names, student or guardian phone numbers, government ID, date of birth and other permitted profile fields | Names for core use. Teacher-entered fields vary by workflow. Government ID used as a login identifier also belongs under User IDs. |
| Personal info → User IDs | Staff account identifier and student record identifiers | Required for staff sign-in and permissions. Account management and security. |
| Personal info → Email address | Staff email or authentication identifier when transmitted as an email address | Confirm handling of actual staff emails and account identifiers. Account management. |
| App activity → App interactions and Other actions | Attendance, recording of memorization and revision, sync and audit events | Required for core use. Security and fraud prevention where used for auditing. |
| App activity → Other user-generated content | Entered educational notes, tasks/requests, reports or official correspondence | Optional features by role. |
| Messages → Other in-app messages | Private staff messages and recipient information | Optional feature by role. |
| Photos and videos → Photos | User-selected photo for a signature or activity when uploaded | Optional. A selected image processed entirely on the device is excluded. An image sent to the server is collected. |
| Device or other IDs | App registration identifier linked to the device and used for sync | Required for offline sync. Security. |
| Financial info → Other financial info | Role-restricted financial data, if the distributed app actually retrieves or transmits it | Confirm from the app’s enabled role capabilities before declaring. |
| Files and docs | User-supplied attachments, if the distributed app can upload them | Confirm uploads. Saving a downloaded report to the phone does not by itself collect a user file. |

**Sharing answer pending deployment verification (D181).** The owner built SendWhats. The academy server sends recipient numbers and message text through that project under D133 and D146. The tracked SendWhats code creates `WHATSAPP-BAILEYS` instances, which connect through WhatsApp Web. It obtains the Evolution endpoint from `EVOLUTION_API_URL`. The owner confirmed that he operates the production deployment and that the academy instance uses Baileys. If the academy controls both deployments under the same publishing entity, the internal handoff is first-party processing. If an external host operates the Evolution service, verify its processing terms and actual handling. Assess the WhatsApp delivery and staff-initiated transfers separately. [Evolution API connection types](https://github.com/evolution-foundation/evolution-api#connection-types) · [WhatsApp Messaging Guidelines](https://www.whatsapp.com/legal/messaging-guidelines) · [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469)

**Evidence to check before selecting a sharing answer**

- The owner administers the production Evolution API at `https://evolution.ahmedhammad.page/` and confirmed Baileys. Inspect the academy instance with the manager or authenticated `GET /webhook/find/{instance}`. The expected SendWhats callback is its deployment’s `/api/v1/webhooks/evolution/{instanceName}`. Check the destination owner and subscribed events, including `SEND_MESSAGE` and `MESSAGES_UPSERT`. Also check the running deployment’s `WEBHOOK_GLOBAL_ENABLED`, `WEBHOOK_GLOBAL_URL`, and enabled integration destinations. Verify ambiguous payloads using a controlled test number and dummy text. Record only destination ownership, event names, and whether recipient identifiers or text were present. [Evolution API configuration](https://github.com/evolution-foundation/evolution-api/blob/main/.env.example) · [WhatsApp legal resources](https://www.whatsapp.com/legal/)
- Verify what leaves the academy’s systems, including recipient numbers, message text and educational summaries, and whether enabled webhooks, logs or other integrations forward those data. Confirm who can access stored message data and how long it is kept, including backups, so deletion can be carried out as documented.
- Apply Google’s service-provider exception only to entities processing on the academy’s instructions. Assess direct staff-initiated transfers against the user-initiated exception. Assess automated guardian delivery separately. Check the font endpoint if the shipped bundle fetches fonts at runtime. [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469)

**Deletion answers confirmed by the owner**

| Play Console field | Answer |
|---|---|
| Account creation | My app does not allow users to create an account. The academy provisions accounts outside the app. |
| Delete account URL | `https://app.sufaraaalquran.com/delete-account`, including when optional. |
| Can users request some or all data be deleted without deleting the account? | No. The policy provides account deletion, plus access and correction through a centre supervisor. |
| Is any data retained? | Yes. De-identified educational and financial records, issued certificates and audit entries are retained. Deleted data may remain in backups for up to 12 months. |

The academy director handles deletion requests sent to `Sufaraalqran@gmail.com`, verifies the requester’s identity, and completes the request within 30 days after verification (owner-confirmed, D181). The published policy also lists the centre supervisor as a contact channel. D166 removes authentication and archives the profile. The director is responsible for completing the personal-data removal and de-identification described in the policy. [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311)

## App access

**Answer** All or some functionality is restricted. Add app access instructions. Enter the username and final password directly in Play Console after the owner provisions the account. Use an active teacher in a fictional circle with fictional students, existing attendance and memorization records, and a downloadable sample report. Finish the first sign-in password change before handing off the credentials. Verify fresh-install access without MFA or any extra approval, and keep credentials valid throughout review.

**Instruction name** Academy teacher demo

**Sign-in instructions**

Enter the supplied username in «رقم الهوية أو اسم المستخدم» and password in «كلمة المرور». Tap «دخول» (Sign in). This Arabic demo account has fictional students and the password change is complete. On «الرئيسية» (Home), tap «سجّل حضورك» (Check in) if prompted, then «ابدأ حلقة اليوم» (Start today's circle) to record attendance or memorization. In «المزيد» (More), open «حضور الطلاب» to download a report and «المزامنة» to check sync.

Confirm the exact labels, credentials and a downloadable report on a fresh install before submission. [App access requirements](https://support.google.com/googleplay/android-developer/answer/9859455)

## Content rating and audience

| IARC questionnaire topic | Draft answer |
|---|---|
| Content-rating category | All other app types (education/staff productivity). Store category is Education. |
| Violence, sexual content, nudity, offensive language, drugs, gambling | No for app-provided content. Confirm exact questions in the console. |
| User-to-user communication or user-generated content | Yes where the question covers private staff messages or content exchanged between authorised staff. No public feed or public user-generated content. |
| User location sharing, purchases, digital goods, ads | No. |
| Unrestricted browsing | No. Link-outs support specific actions, such as WhatsApp delivery. |

Select **18 and over** as the sole target age group. The academy provisions accounts for adult staff. Some records concern minors. The app’s intended users are staff. Use `Sufaraalqran@gmail.com` for the rating contact.

## Release sequence

1. Open Production, create a release, upload the verified `1.3.6+5014` bundle, add the release notes above, and save the draft. Confirm Play App Signing at setup. [Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756)
2. D193 skips Internal testing. The academy’s personal Play account was created in 2020. The closed-test rule for personal accounts created after November 13, 2023 does not apply. [Google Play testing rules](https://support.google.com/googleplay/android-developer/answer/14151465)
3. Complete Data safety, app access with working demo credentials, graphics, and the required Console forms before production review. The owner submits the release for review and publishes it.
5. After launch, add the public Play link next to the APK download as approved in D179. For future website releases, Play Console offers a signed universal APK from the same bundle. Using that artifact on the website keeps the signing key consistent across both channels and gives current debug-APK users a one-time migration. [Download a Play-signed universal APK](https://support.google.com/googleplay/android-developer/answer/9844279)

## رسالة الانتقال للمعلمين

زملاءنا معلّمي الأكاديمية، عند إتاحة تطبيق «سفراء القرآن» على Google Play، افتحوا النسخة القديمة مع اتصال بالإنترنت. من شاشة «المزامنة» تأكدوا من إرسال جميع عمليات الرصد المعلّقة. بعد اكتمال الإرسال، احذفوا النسخة القديمة، ثم ثبّتوا التطبيق من Google Play وسجّلوا الدخول بحساب الأكاديمية. حذف النسخة القديمة قبل اكتمال المزامنة يفقد أي رصد لم يُرسل بعد.
