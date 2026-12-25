<div align="center">
  <img src="Preview.png" alt="PGClock Preview" width="900">
</div>

<h1 align="center">PGClock</h1>

<p align="center">
  نسخهٔ استاندارد — قالب شیشه‌ای صفحهٔ اشتراک برای Pasarguard
</p>

<p align="center">
  <a href="#نصب-خودکار">نصب خودکار</a> ·
  <a href="#نصب-دستی">نصب دستی</a> ·
  <a href="#نصب-روی-هاست">نصب روی هاست</a> ·
  <a href="#تنظیمات-پنل">تنظیمات پنل</a> ·
  <a href="#نسخه‌های-دیگر">نسخه‌های دیگر</a>
</p>

---

## ویژگی‌ها

- رابط شیشه‌ای برای موبایل، تبلت و دسکتاپ
- اطلاعات اشتراک، هشدارها و نمودار مصرف
- اپلیکیشن‌ها و اعلان‌ها از پنل
- کپی، QR و دانلود WireGuard برای کانفیگ‌ها
- تشخیص OS و مرتب‌سازی اپ‌ها
- قابل نصب روی سرور پنل یا هاست اشتراکی (PHP)
- یک فایل HTML — بدون Node.js و build

---

## نصب خودکار

روی سرور **Ubuntu** با Pasarguard نصب‌شده:

```bash
curl -fsSL https://raw.githubusercontent.com/Mrclocks/PGClock/main/install.sh -o /tmp/pgclock-install.sh && sudo bash /tmp/pgclock-install.sh
```

یا:

```bash
wget -qO /tmp/pgclock-install.sh https://raw.githubusercontent.com/Mrclocks/PGClock/main/install.sh && sudo bash /tmp/pgclock-install.sh
```

در منو گزینه **۲) PGClock** را انتخاب کنید.

### اسکریپت چه کار می‌کند؟

1. منوی انتخاب نسخه: `۱) Lite` · `۲) PGClock` · `۳) Plus` · `۴) Pro`
2. انتخاب محل نصب: `۱) سرور Pasarguard` (پیش‌فرض) یا `۲) هاست اشتراکی` (ساخت فایل zip — بخش [نصب روی هاست](#نصب-روی-هاست))

برای نصب روی سرور پنل:

1. ذخیرهٔ `index.html` در:

```text
/var/lib/pasarguard/templates/subscription/index.html
```

2. به‌روزرسانی `/opt/pasarguard/.env`:

```env
CUSTOM_TEMPLATES_DIRECTORY="/var/lib/pasarguard/templates/"
SUBSCRIPTION_PAGE_TEMPLATE="subscription/index.html"
```

3. اجرای `pasarguard restart` (با تأیید شما)

> **پیش‌نیازها:** `curl` یا `wget` — و `python3` برای Pro و ساخت پکیج هاست
>
> - فایل جدید اول کامل دانلود و بررسی می‌شود و بعد جایگزین می‌شود؛ اگر دانلود قطع شود قالب فعلی سالم می‌ماند.
> - قالب قبلی در `index.html.bak` و فایل `.env` قبلی در `.env.pgclock.bak` ذخیره می‌شود. این دو نسخهٔ اصلی در نصب‌های بعدی بازنویسی نمی‌شوند؛ نسخهٔ پیش از آخرین نصب با پسوند `.prev` ذخیره می‌شود.

---

## نصب دستی

### ۱. دانلود قالب

```bash
sudo mkdir -p /var/lib/pasarguard/templates/subscription/
sudo curl -fsSL "https://raw.githubusercontent.com/Mrclocks/PGClock/main/index.html?t=$(date +%s)" \
  -o /tmp/pgclock-index.html && \
  sudo mv /tmp/pgclock-index.html /var/lib/pasarguard/templates/subscription/index.html
```

### ۲. تنظیم Pasarguard

```bash
sudo nano /opt/pasarguard/.env
```

اضافه یا به‌روز کنید:

```env
CUSTOM_TEMPLATES_DIRECTORY="/var/lib/pasarguard/templates/"
SUBSCRIPTION_PAGE_TEMPLATE="subscription/index.html"
```

### ۳. راه‌اندازی مجدد

```bash
sudo pasarguard restart
```

---

## نصب روی هاست

قالب را می‌توانید روی یک هاست اشتراکی (cPanel، DirectAdmin و ...) هم نصب کنید؛ مثلاً وقتی دامنهٔ پنل فیلتر است یا نمی‌خواهید آدرس پنل دیده شود.

**نحوهٔ کار:** کاربر صفحهٔ اشتراک را از هاست می‌بیند. بقیهٔ درخواست‌ها (اطلاعات کاربر، کانفیگ‌ها، اپلیکیشن‌ها، نمودار مصرف و دریافت اشتراک توسط اپ‌هایی مثل v2rayNG) را فایل `index.php` به پنل می‌فرستد و جواب را برمی‌گرداند. نصب قالب روی خود پنل لازم نیست.

**پیش‌نیاز هاست:**

- PHP 7 یا بالاتر با افزونهٔ cURL (در اکثر هاست‌ها فعال است)
- وب‌سرور Apache یا LiteSpeed با `mod_rewrite` (برای nginx پایین را ببینید)
- هاست باید بتواند به آدرس و پورت پنل وصل شود

### روش ۱ — با اسکریپت (پیشنهادی)

1. اسکریپت [نصب خودکار](#نصب-خودکار) را روی سرور اجرا کنید و نسخه را انتخاب کنید.
2. در مرحلهٔ «محل نصب» گزینهٔ **۲) Shared hosting** را بزنید.
3. آدرس پنل را وارد کنید (مثلاً `https://panel.domain.com:8443`).
4. فایل zip آماده در پوشهٔ home ساخته می‌شود (مسیر دقیق در پایان نمایش داده می‌شود). آن را در هاست آپلود و Extract کنید.

### روش ۲ — دستی

1. سه فایل پوشهٔ [`Host Version`](Host%20Version) را دانلود کنید: `index.html`، `index.php` و `.htaccess`
2. در `index.php` آدرس پنل را وارد کنید:

```php
const BASE_URL = 'https://panel.domain.com:8443';
```

3. فایل‌ها را در ریشهٔ یک دامنه یا ساب‌دامنه آپلود کنید (مثلاً `public_html` مربوط به `sub.domain.com`). `.htaccess` فایل مخفی است؛ در File Manager گزینهٔ نمایش فایل‌های مخفی را بزنید و مطمئن شوید آپلود شده.
4. آدرس `https://sub.domain.com/sub/<token>` را باز کنید.

### تنظیمات `index.php`

| تنظیم | پیش‌فرض | توضیح |
|---|---|---|
| `BASE_URL` | — | آدرس پنل Pasarguard (بدون `/` در انتها) |
| `SERVE_LOCAL_TEMPLATE` | `true` | صفحهٔ اشتراک از `index.html` همین پوشه نمایش داده شود |
| `REWRITE_SUB_LINKS` | `true` | لینک‌های «افزودن اشتراک» در بخش اپ‌ها به آدرس هاست تبدیل شوند |
| `VERIFY_SSL` | `false` | اگر پنل گواهی SSL معتبر دارد `true` کنید؛ نصب خودکار این را بررسی و خودش تنظیم می‌کند |
| `REQUEST_TIMEOUT` | `25` | حداکثر زمان انتظار برای پاسخ پنل (ثانیه) |

### به‌روزرسانی

برای نسخهٔ جدید قالب فقط `index.html` را جایگزین کنید؛ `index.php` و تنظیماتش دست نمی‌خورد. می‌توانید با اسکریپت یک پکیج جدید بسازید و فقط `index.html` آن را آپلود کنید.

### نکته‌ها

- پراکسی فقط مسیرهای اشتراک را به پنل می‌فرستد؛ داشبورد و API پنل از روی این دامنه در دسترس نیستند.
- قالب را در **ریشهٔ دامنه یا ساب‌دامنه** نصب کنید. در زیرپوشه (مثل `domain.com/pg/`) باز کردن لینک `/pg/sub/<token>` کار می‌کند، ولی فرم ورود توکن صفحهٔ اصلی فقط در ریشه کار می‌کند.
- لینکی که پنل در خود اپ‌ها و ربات‌ها به کاربر می‌دهد آدرس پنل است. اگر می‌خواهید آن هم آدرس هاست باشد، پیشوند آدرس اشتراک را در تنظیمات پنل روی آدرس هاست بگذارید.
- IP واقعی کاربر (حتی پشت Cloudflare)، User-Agent و هدرهای دستگاه (HWID) به پنل منتقل می‌شوند؛ پس محدودیت دستگاه پنل درست کار می‌کند.
- هاست و پنل هر دو می‌توانند پشت Cloudflare باشند.

### رفع اشکال

| مشکل | علت و راه‌حل |
|---|---|
| خطای `Error ! Panel is not reachable.` | هاست به پنل وصل نمی‌شود: `BASE_URL` و پورت را چک کنید؛ بعضی هاست‌ها پورت‌های غیر از 80/443 را می‌بندند — از پشتیبانی هاست بخواهید باز کنند یا پنل را روی 443 در دسترس بگذارید |
| خطای 404 برای `/sub/<token>` | `.htaccess` آپلود نشده یا `mod_rewrite` فعال نیست |
| خطای `PHP cURL extension is not enabled` | افزونهٔ cURL را در بخش PHP هاست (Select PHP Version) فعال کنید |
| صفحه باز می‌شود ولی اطلاعات نمی‌آید | توکن اشتباه است یا پنل خطا می‌دهد؛ همان لینک را مستقیم روی پنل امتحان کنید |

### nginx

برای nginx به‌جای `.htaccess`:

```nginx
location / {
    rewrite ^ /index.php last;
}
location = /index.php {
    include fastcgi_params;
    fastcgi_param SCRIPT_FILENAME $document_root/index.php;
    fastcgi_pass unix:/run/php/php-fpm.sock;
}
```

---

## تنظیمات پنل

1. پنل Pasarguard → **Settings → Subscription**
2. ویرایش **announcement** و **announcement link**
3. افزودن/ویرایش اپ‌ها در بخش apps

---

## نسخه‌های دیگر

- [PGClock Lite](https://github.com/Mrclocks/PGClockLite) — سبک‌تر و سریع‌تر
- [PGClock Plus](https://github.com/Mrclocks/PGClockPlus) — ساده، تمیز و زیبا
- [PGClock Pro](https://github.com/Mrclocks/PGClockPRO) — برند، زیرعنوان و لوگوی سفارشی
