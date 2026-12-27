/// Complete bundled web client HTML/CSS/JS for OmdaShare Web Share.
/// Guarantees that Web Share works out of the box with ZERO external files needed.
const String kEmbeddedWebClientHtml = r'''<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
  <title>OmdaShare</title>
  <meta name="description" content="OmdaShare">
  <meta name="theme-color" content="#F6F6F4">
  <style>
    /* ── Tokens ─────────────────────────────────────────────── */
    :root {
      --bg:          #F5F5F4;
      --surface:     #FFFFFF;
      --border:      #DEDED9;
      --divider:     #E5E5E0;
      --chip:        #EFEFEC;
      --track:       #E3E3DF;
      --outline:     #DEDED9;
      --text:        #1A1A1A;
      --muted:       #5F6368;
      --primary:     #0F7B5C;
      --primary-fg:  #FFFFFF;
      --radius-card: 16px;
      --radius-btn:  14px;
      --radius-sm:   10px;
    }
    body[data-theme="dark"] {
      --bg:          #111312;
      --surface:     #1B1E1D;
      --border:      #2E3331;
      --divider:     #262A28;
      --chip:        #262A28;
      --track:       #2A2F2D;
      --outline:     #2E3331;
      --text:        #F2F4F3;
      --muted:       #9AA39F;
      --primary:     #2BB88A;
      --primary-fg:  #04201A;
    }

    /* ── Base ───────────────────────────────────────────────── */
    *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
    html { -webkit-text-size-adjust: 100%; }
    body {
      font-family: Cairo, system-ui, -apple-system, "Segoe UI", sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.45;
      min-height: 100dvh;
      -webkit-font-smoothing: antialiased;
    }
    button { font: inherit; color: inherit; background: none; border: none; cursor: pointer; }
    a { color: inherit; text-decoration: none; }
    input[type="file"] {
      position: absolute;
      width: 1px;
      height: 1px;
      padding: 0;
      margin: -1px;
      overflow: hidden;
      clip: rect(0, 0, 0, 0);
      white-space: nowrap;
      border: 0;
    }
    svg { display: block; }

    /* ── Page ───────────────────────────────────────────────── */
    .page { max-width: 600px; margin: 0 auto; padding: 0 24px 72px; }

    .topbar {
      display: flex; align-items: center; justify-content: space-between;
      gap: 12px;
      padding: 24px 0 0;
    }
    .brand { font-size: 13px; font-weight: 600; color: var(--muted); letter-spacing: 0.2px; }
    .topbar-actions { display: flex; align-items: center; gap: 8px; }
    .ghost-btn {
      height: 36px; padding: 0 14px;
      display: inline-flex; align-items: center; justify-content: center;
      background: var(--surface);
      border: 1px solid var(--outline);
      border-radius: var(--radius-btn);
      color: var(--muted);
      font-size: 13px; font-weight: 600;
    }
    .ghost-btn:hover { color: var(--text); }
    .ghost-btn.icon-only { width: 36px; padding: 0; }
    .ghost-btn svg { width: 16px; height: 16px; }
    .ghost-btn .icon-sun { display: none; }
    body[data-theme="dark"] .ghost-btn .icon-sun { display: block; }
    body[data-theme="dark"] .ghost-btn .icon-moon { display: none; }

    /* ── Screen title ───────────────────────────────────────── */
    .title {
      font-size: 24px; font-weight: 700; line-height: 1.25;
      padding: 40px 0 0;
    }
    .meta {
      display: flex; flex-wrap: wrap; align-items: center;
      gap: 8px 16px;
      padding: 12px 0 0;
    }
    .peer { display: inline-flex; align-items: center; gap: 12px; min-width: 0; }
    .avatar {
      width: 40px; height: 40px; flex-shrink: 0;
      border-radius: 50%;
      background: var(--chip); color: var(--text);
      display: flex; align-items: center; justify-content: center;
      font-size: 16px; font-weight: 600;
    }
    .peer-meta { display: flex; flex-direction: column; line-height: 1.3; min-width: 0; }
    .peer-meta strong {
      display: block;
      font-size: 16px; font-weight: 400;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
      max-width: 60vw;
    }
    .peer-meta span { font-size: 13px; color: var(--muted); }
    .count { font-size: 13px; color: var(--muted); }

    /* ── Card ───────────────────────────────────────────────── */
    .card {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: var(--radius-card);
      overflow: hidden;
      margin-top: 20px;
    }

    /* ── File rows ──────────────────────────────────────────── */
    .file-item {
      display: flex; align-items: center; gap: 12px;
      padding: 14px 16px;
    }
    .file-item + .file-item { border-top: 1px solid var(--divider); }
    .file-item:hover { background: var(--bg); }
    .file-icon {
      width: 40px; height: 40px; flex-shrink: 0;
      border-radius: var(--radius-sm);
      background: var(--chip); color: var(--muted);
      display: flex; align-items: center; justify-content: center;
    }
    .file-icon svg { width: 20px; height: 20px; }
    .file-info { flex: 1; min-width: 0; }
    .file-name {
      font-size: 16px; font-weight: 400;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .file-size { font-size: 13px; color: var(--muted); margin-top: 2px; }
    .btn-dl {
      flex-shrink: 0;
      padding: 6px 10px;
      border-radius: var(--radius-sm);
      color: var(--text);
      font-size: 13px; font-weight: 600;
      white-space: nowrap;
    }
    .btn-dl:hover { background: var(--chip); }

    /* ── Buttons ────────────────────────────────────────────── */
    .btn-primary {
      display: flex; align-items: center; justify-content: center;
      width: 100%; height: 52px;
      margin-top: 16px;
      background: var(--primary); color: var(--primary-fg);
      border-radius: var(--radius-btn);
      font-size: 16px; font-weight: 600;
    }
    .btn-primary:active { opacity: 0.9; }
    .btn-outline {
      display: flex; align-items: center; justify-content: center;
      width: 100%; height: 52px;
      background: var(--surface); color: var(--text);
      border: 1px solid var(--outline);
      border-radius: var(--radius-btn);
      font-size: 16px; font-weight: 600;
    }
    .btn-outline:hover { border-color: var(--muted); }

    /* ── Upload tile ────────────────────────────────────────── */
    .upload-zone {
      display: flex; align-items: center; gap: 16px;
      padding: 20px 16px;
      cursor: pointer;
    }
    .upload-zone:hover { background: var(--bg); }
    .upload-zone.drag-over { box-shadow: inset 0 0 0 2px var(--primary); }
    .upload-icon {
      width: 52px; height: 52px; flex-shrink: 0;
      border-radius: var(--radius-btn);
      background: var(--chip); color: var(--text);
      display: flex; align-items: center; justify-content: center;
    }
    .upload-icon svg { width: 24px; height: 24px; }
    .upload-copy { min-width: 0; }
    .upload-zone-title { font-size: 22px; font-weight: 700; line-height: 1.25; }
    .upload-zone-sub { font-size: 13px; color: var(--muted); margin-top: 2px; }

    /* ── Transfer progress ──────────────────────────────────── */
    .upload-progress { display: none; padding: 24px 20px 20px; }
    .upload-progress.visible { display: block; }
    .progress-pct {
      font-size: 72px; font-weight: 700; line-height: 1;
      letter-spacing: -2px;
    }
    .progress-track {
      height: 8px; border-radius: 4px;
      background: var(--track);
      overflow: hidden;
    }
    .progress-fill {
      height: 100%; width: 0;
      background: var(--primary);
      border-radius: 4px;
      transition: width 0.2s ease;
    }
    .upload-progress .progress-track { margin-top: 20px; }
    .upload-speed-row {
      display: flex; align-items: center; justify-content: space-between;
      gap: 12px;
      margin-top: 12px;
      font-size: 13px; color: var(--muted);
    }
    .upload-speed-val { font-variant-numeric: tabular-nums; }

    /* ── Upload queue ───────────────────────────────────────── */
    .upload-queue { display: none; }
    .upload-queue.visible { display: block; }
    .upload-item {
      padding: 14px 16px;
      border-top: 1px solid var(--divider);
    }
    .upload-item-head { display: flex; align-items: center; gap: 12px; }
    .upload-item-name {
      flex: 1; min-width: 0;
      font-size: 16px;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .upload-item-size { font-size: 13px; color: var(--muted); white-space: nowrap; }
    .upload-item-status {
      font-size: 13px; font-weight: 600;
      color: var(--muted);
      white-space: nowrap;
    }
    .upload-item.is-active .upload-item-status { color: var(--primary); }
    .upload-item-status.done { color: var(--muted); }
    .upload-item-status.error { color: var(--text); }
    .upload-item .progress-track { display: none; margin-top: 12px; }
    .upload-item.is-active .progress-track { display: block; }

    /* ── Success ────────────────────────────────────────────── */
    .upload-success {
      display: none; flex-direction: column; align-items: center;
      gap: 12px;
      padding: 28px 20px 24px;
      text-align: center;
    }
    .upload-success.visible { display: flex; }
    .success-mark {
      width: 40px; height: 40px;
      border-radius: 50%;
      background: var(--chip); color: var(--primary);
      display: flex; align-items: center; justify-content: center;
    }
    .success-mark svg { width: 20px; height: 20px; }
    .upload-success p { font-size: 22px; font-weight: 700; }
    .upload-success small { font-size: 13px; color: var(--muted); }

    /* ── States ─────────────────────────────────────────────── */
    .empty-state {
      display: flex; flex-direction: column; align-items: center;
      gap: 12px;
      padding: 36px 20px;
      text-align: center;
      font-size: 13px; color: var(--muted);
    }
    .empty-state svg { width: 28px; height: 28px; }
    .empty-state.is-error { color: var(--text); }

    /* ── Skeleton ───────────────────────────────────────────── */
    .sk-row { display: flex; align-items: center; gap: 12px; padding: 14px 16px; }
    .sk-row + .sk-row { border-top: 1px solid var(--divider); }
    .skeleton { background: var(--track); border-radius: 6px; }
    .sk-icon { width: 40px; height: 40px; border-radius: var(--radius-sm); flex-shrink: 0; }
    .sk-info { flex: 1; min-width: 0; }
    .sk-name { height: 12px; width: 55%; margin-bottom: 8px; }
    .sk-size { height: 10px; width: 25%; }
    .sk-btn { width: 48px; height: 24px; border-radius: 8px; flex-shrink: 0; }

    /* ── PIN Gate ───────────────────────────────────────────── */
    .pin-gate {
      display: none;
      margin-top: 32px;
      padding: 24px 20px;
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: var(--radius-card);
      text-align: center;
    }
    .pin-gate.visible { display: block; }
    .pin-gate h2 { font-size: 20px; font-weight: 700; margin-bottom: 6px; }
    .pin-gate p { font-size: 13px; color: var(--muted); margin-bottom: 16px; }
    .pin-input {
      width: 180px;
      height: 46px;
      text-align: center;
      font-size: 20px;
      font-weight: 700;
      letter-spacing: 6px;
      border: 1px solid var(--outline);
      border-radius: var(--radius-sm);
      background: var(--bg);
      color: var(--text);
      outline: none;
      margin-bottom: 12px;
    }
    .pin-input:focus { border-color: var(--primary); }
    .pin-err { color: #dc2626; font-size: 12px; min-height: 18px; margin-bottom: 10px; }
  </style>
</head>
<body data-theme="light">
<div class="page">

  <header class="topbar">
    <span class="brand">OmdaShare</span>
    <div class="topbar-actions">
      <select class="ghost-btn" id="selLang" onchange="setLang(this.value)" aria-label="Language">
        <option value="ar">العربية</option>
        <option value="en">English</option>
        <option value="fr">Français</option>
        <option value="es">Español</option>
        <option value="de">Deutsch</option>
        <option value="ur">اردو</option>
      </select>
      <button class="ghost-btn icon-only" id="btnTheme" onclick="toggleTheme()" aria-label="Toggle theme">
        <svg class="icon-moon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M21 12.8A9 9 0 1111.2 3a7 7 0 009.8 9.8z"/>
        </svg>
        <svg class="icon-sun" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="12" cy="12" r="4"/>
          <path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4"/>
        </svg>
      </button>
    </div>
  </header>

  <div class="pin-gate" id="pinGate">
    <h2 id="lblPinTitle">أدخل رمز الحماية (PIN)</h2>
    <p id="lblPinSub">الجلسة محمية برمز ظاهر على شاشة المرسل</p>
    <input class="pin-input" id="pinInput" dir="ltr" type="password" inputmode="numeric" maxlength="8" placeholder="••••" onkeydown="if(event.key==='Enter')submitPin()">
    <div class="pin-err" id="pinErr"></div>
    <button class="btn-primary" id="btnUnlock" onclick="submitPin()" style="margin-top:0">دخول</button>
  </div>

  <main id="mainContent">
    <!-- Received files -->
    <section id="filesSection">
      <h1 class="title" id="lblShared">الملفات المشتركة</h1>

      <div class="meta">
        <div class="peer" id="heroSender" style="display:none">
          <div class="avatar" id="deviceAvatar">F</div>
          <div class="peer-meta">
            <strong id="senderName">…</strong>
            <span id="heroSubtitle">يشارك معك</span>
          </div>
        </div>
        <p class="count"><span id="heroCount">…</span> <span id="heroWord">ملفات</span></p>
      </div>

      <div class="card" id="fileCard">
        <div id="skeletonLoader">
          <div class="sk-row"><div class="skeleton sk-icon"></div><div class="sk-info"><div class="skeleton sk-name"></div><div class="skeleton sk-size"></div></div><div class="skeleton sk-btn"></div></div>
          <div class="sk-row"><div class="skeleton sk-icon"></div><div class="sk-info"><div class="skeleton sk-name"></div><div class="skeleton sk-size"></div></div><div class="skeleton sk-btn"></div></div>
          <div class="sk-row"><div class="skeleton sk-icon"></div><div class="sk-info"><div class="skeleton sk-name"></div><div class="skeleton sk-size"></div></div><div class="skeleton sk-btn"></div></div>
        </div>
        <div id="fileList"></div>
      </div>

      <a href="/download-all-zip" class="btn-primary" id="btnDownloadAll" style="display:none" download>
        <span id="lblDownloadAll">تحميل الكل كملف ZIP</span>
      </a>
    </section>

    <!-- Send files back -->
    <section>
      <h2 class="title" id="lblUploadTitle">إرسال ملفات</h2>

      <div class="card">
        <input type="file" id="fileInput" multiple onchange="handleFiles(this.files)">
        <label class="upload-zone" id="uploadZone" for="fileInput">
          <div class="upload-icon">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
              <path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4"/>
              <path d="M17 8l-5-5-5 5"/>
              <path d="M12 3v12"/>
            </svg>
          </div>
          <div class="upload-copy">
            <div class="upload-zone-title" id="lblUploadPrompt">إرسال ملفات</div>
            <div class="upload-zone-sub" id="lblUploadSub">اضغط أو اسحب الملفات</div>
          </div>
        </label>

        <div class="upload-progress" id="speedRow">
          <div class="progress-pct" id="progressPct">0%</div>
          <div class="progress-track"><div class="progress-fill" id="progressBar"></div></div>
          <div class="upload-speed-row">
            <span id="lblUploading">جاري الرفع</span>
            <span class="upload-speed-val" id="speedVal">0 KB/s</span>
          </div>
        </div>

        <div class="upload-queue" id="uploadQueue"></div>

        <div class="upload-success" id="uploadSuccess">
          <div class="success-mark">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
              <path d="M20 6L9 17l-5-5"/>
            </svg>
          </div>
          <p id="lblSuccessTitle">تم الإرسال</p>
          <small id="lblSuccessSub">على الجهاز الآخر</small>
          <button class="btn-outline" id="btnUploadAgain" onclick="resetUpload()">إرسال ملفات أخرى</button>
        </div>
      </div>
    </section>
  </main>

</div>
<script>
/* ── State ────────────────────────────────────────────── */
const SUPPORTED_LANGS = ['ar', 'en', 'fr', 'es', 'de', 'ur'];
let currentLang = (() => {
  const saved = localStorage.getItem('fd_lang');
  if (saved && SUPPORTED_LANGS.includes(saved)) return saved;
  const nav = (navigator.language || 'en').split('-')[0].toLowerCase();
  return SUPPORTED_LANGS.includes(nav) ? nav : 'en';
})();
let isDark = localStorage.getItem('fd_theme') === 'dark';
let uploadInProgress = false;

/* ── i18n ─────────────────────────────────────────────── */
const T = {
  ar: {
    heroSubtitle:    'يشارك معك',
    heroWord:        'ملف',
    heroWordPlural:  'ملفات',
    lblShared:       'الملفات المشتركة',
    lblDownloadAll:  'تحميل الكل كملف ZIP',
    lblUploadTitle:  'إرسال ملفات',
    lblUploadPrompt: 'إرسال ملفات',
    lblUploadSub:    'اضغط أو اسحب الملفات',
    lblUploading:    'جاري الرفع',
    lblSuccessTitle: 'تم الإرسال',
    lblSuccessSub:   'على الجهاز الآخر',
    btnUploadAgain:  'إرسال ملفات أخرى',
    btnDownload:     'تحميل',
    statusPending:   'انتظار',
    statusDone:      'تم',
    statusFailed:    'فشل',
    statusDeclined:  'مرفوض',
    noFiles:         'لا توجد ملفات مشتركة',
    loadError:       'تعذّر تحميل الملفات',
    pinTitle:        'أدخل رمز الحماية (PIN)',
    pinSub:          'الجلسة محمية برمز ظاهر على شاشة المرسل',
    pinBtn:          'دخول',
    pinWrong:        'الرمز غير صحيح، حاول مرة أخرى',
  },
  en: {
    heroSubtitle:    'is sharing with you',
    heroWord:        'file',
    heroWordPlural:  'files',
    lblShared:       'Shared files',
    lblDownloadAll:  'Download all as ZIP',
    lblUploadTitle:  'Send files',
    lblUploadPrompt: 'Send files',
    lblUploadSub:    'Tap or drop files',
    lblUploading:    'Uploading',
    lblSuccessTitle: 'Sent',
    lblSuccessSub:   'to the other device',
    btnUploadAgain:  'Send more files',
    btnDownload:     'Download',
    statusPending:   'Waiting',
    statusDone:      'Done',
    statusFailed:    'Failed',
    statusDeclined:  'Declined',
    noFiles:         'No shared files',
    loadError:       'Could not load files',
    pinTitle:        'Enter access PIN',
    pinSub:          'This session is protected with a PIN shown on the sender screen',
    pinBtn:          'Unlock',
    pinWrong:        'Incorrect PIN, please try again',
  },
  fr: {
    heroSubtitle:    'partage avec vous',
    heroWord:        'fichier',
    heroWordPlural:  'fichiers',
    lblShared:       'Fichiers partagés',
    lblDownloadAll:  'Tout télécharger en ZIP',
    lblUploadTitle:  'Envoyer des fichiers',
    lblUploadPrompt: 'Envoyer des fichiers',
    lblUploadSub:    'Appuyez ou déposez des fichiers',
    lblUploading:    'Envoi en cours',
    lblSuccessTitle: 'Envoyé',
    lblSuccessSub:   'vers l’autre appareil',
    btnUploadAgain:  'Envoyer d’autres fichiers',
    btnDownload:     'Télécharger',
    statusPending:   'En attente',
    statusDone:      'Terminé',
    statusFailed:    'Échec',
    statusDeclined:  'Refusé',
    noFiles:         'Aucun fichier partagé',
    loadError:       'Impossible de charger les fichiers',
    pinTitle:        'Saisir le code PIN',
    pinSub:          'Session protégée par le code affiché sur l’appareil émetteur',
    pinBtn:          'Déverrouiller',
    pinWrong:        'Code PIN incorrect, veuillez réessayer',
  },
  es: {
    heroSubtitle:    'comparte contigo',
    heroWord:        'archivo',
    heroWordPlural:  'archivos',
    lblShared:       'Archivos compartidos',
    lblDownloadAll:  'Descargar todo en ZIP',
    lblUploadTitle:  'Enviar archivos',
    lblUploadPrompt: 'Enviar archivos',
    lblUploadSub:    'Toca o suelta archivos',
    lblUploading:    'Subiendo',
    lblSuccessTitle: 'Enviado',
    lblSuccessSub:   'al otro dispositivo',
    btnUploadAgain:  'Enviar más archivos',
    btnDownload:     'Descargar',
    statusPending:   'En espera',
    statusDone:      'Listo',
    statusFailed:    'Error',
    statusDeclined:  'Rechazado',
    noFiles:         'No hay archivos compartidos',
    loadError:       'No se pudieron cargar los archivos',
    pinTitle:        'Ingresa el PIN de acceso',
    pinSub:          'Sesión protegida con un PIN mostrado en el dispositivo emisor',
    pinBtn:          'Desbloquear',
    pinWrong:        'PIN incorrecto, intenta de nuevo',
  },
  de: {
    heroSubtitle:    'teilt mit dir',
    heroWord:        'Datei',
    heroWordPlural:  'Dateien',
    lblShared:       'Geteilte Dateien',
    lblDownloadAll:  'Alles als ZIP herunterladen',
    lblUploadTitle:  'Dateien senden',
    lblUploadPrompt: 'Dateien senden',
    lblUploadSub:    'Tippen oder Dateien ablegen',
    lblUploading:    'Hochladen',
    lblSuccessTitle: 'Gesendet',
    lblSuccessSub:   'an das andere Gerät',
    btnUploadAgain:  'Weitere Dateien senden',
    btnDownload:     'Herunterladen',
    statusPending:   'Wartet',
    statusDone:      'Fertig',
    statusFailed:    'Fehler',
    statusDeclined:  'Abgelehnt',
    noFiles:         'Keine geteilten Dateien',
    loadError:       'Dateien konnten nicht geladen werden',
    pinTitle:        'Zugangs-PIN eingeben',
    pinSub:          'Sitzung ist mit einer PIN vom Sendegerät geschützt',
    pinBtn:          'Entsperren',
    pinWrong:        'Falsche PIN, bitte erneut versuchen',
  },
  ur: {
    heroSubtitle:    'آپ کے ساتھ شیئر کر رہا ہے',
    heroWord:        'فائل',
    heroWordPlural:  'فائلیں',
    lblShared:       'شیئر کردہ فائلیں',
    lblDownloadAll:  'سب ZIP کے طور پر ڈاؤن لوڈ کریں',
    lblUploadTitle:  'فائلیں بھیجیں',
    lblUploadPrompt: 'فائلیں بھیجیں',
    lblUploadSub:    'فائلیں منتخب کریں یا یہاں چھوڑیں',
    lblUploading:    'اپ لوڈ ہو رہا ہے',
    lblSuccessTitle: 'بھیج دیا گیا',
    lblSuccessSub:   'دوسرے آلے پر',
    btnUploadAgain:  'مزید فائلیں بھیجیں',
    btnDownload:     'ڈاؤن لوڈ',
    statusPending:   'انتظار',
    statusDone:      'مکمل',
    statusFailed:    'ناکام',
    statusDeclined:  'مسترد',
    noFiles:         'کوئی شیئر کردہ فائل نہیں',
    loadError:       'فائلیں لوڈ نہیں ہو سکیں',
    pinTitle:        'رسائی پن (PIN) درج کریں',
    pinSub:          'یہ سیشن بھیجنے والے آلے پر دکھائے گئے PIN سے محفوظ ہے',
    pinBtn:          'کھولیں',
    pinWrong:        'غلط PIN، دوبارہ کوشش کریں',
  }
};

function t(key) { return (T[currentLang] && T[currentLang][key]) || T.en[key] || key; }

function applyLang() {
  const isRtl = currentLang === 'ar' || currentLang === 'ur';
  document.documentElement.lang = currentLang;
  document.documentElement.dir  = isRtl ? 'rtl' : 'ltr';
  const sel = document.getElementById('selLang');
  if (sel) sel.value = currentLang;
  document.getElementById('heroSubtitle').textContent   = t('heroSubtitle');
  document.getElementById('heroWord').textContent       = heroWordForCount(lastCount);
  document.getElementById('lblShared').textContent      = t('lblShared');
  document.getElementById('lblDownloadAll').textContent = t('lblDownloadAll');
  document.getElementById('lblUploadTitle').textContent = t('lblUploadTitle');
  document.getElementById('lblUploadPrompt').textContent= t('lblUploadPrompt');
  document.getElementById('lblUploadSub').textContent   = t('lblUploadSub');
  document.getElementById('lblUploading').textContent   = t('lblUploading');
  document.getElementById('lblSuccessTitle').textContent= t('lblSuccessTitle');
  document.getElementById('lblSuccessSub').textContent  = t('lblSuccessSub');
  document.getElementById('btnUploadAgain').textContent = t('btnUploadAgain');
  document.getElementById('lblPinTitle').textContent    = t('pinTitle');
  document.getElementById('lblPinSub').textContent      = t('pinSub');
  document.getElementById('btnUnlock').textContent      = t('pinBtn');
  // re-render file list buttons if already loaded
  renderFileListButtons();
}

function setLang(lang) {
  if (!SUPPORTED_LANGS.includes(lang)) return;
  currentLang = lang;
  localStorage.setItem('fd_lang', currentLang);
  applyLang();
}

/* ── Theme ────────────────────────────────────────────── */
function applyTheme() {
  document.body.setAttribute('data-theme', isDark ? 'dark' : 'light');
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute('content', isDark ? '#121211' : '#F6F6F4');
}
function toggleTheme() {
  isDark = !isDark;
  localStorage.setItem('fd_theme', isDark ? 'dark' : 'light');
  applyTheme();
}

/* ── File type icons ──────────────────────────────────── */
const FILE_TYPES = {
  video:   ['mp4','mkv','avi','mov','wmv','flv','webm','3gp','m4v','ts'],
  image:   ['jpg','jpeg','png','gif','webp','bmp','heic','avif','svg','tiff'],
  audio:   ['mp3','wav','flac','aac','ogg','m4a','opus','wma'],
  pdf:     ['pdf'],
  apk:     ['apk','aab','ipa'],
  archive: ['zip','rar','7z','tar','gz','bz2','xz'],
  doc:     ['doc','docx','xls','xlsx','ppt','pptx','txt','csv','rtf','odt'],
};

const SVG_ICONS = {
  video: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="4" width="16" height="16" rx="2"/><polygon points="22 8 22 16 18 12"/></svg>`,
  image: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="M21 15l-5-5L5 21"/></svg>`,
  audio: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>`,
  pdf:   `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6M9 13h6M9 17h4"/></svg>`,
  apk:   `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 3l14 9-14 9V3z"/></svg>`,
  archive:`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 8V21H3V8"/><path d="M23 3H1v5h22V3z"/><path d="M10 12h4"/></svg>`,
  doc:   `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6M16 13H8M16 17H8M10 9H8"/></svg>`,
  generic:`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6"/></svg>`,
};

function getFileType(name) {
  const ext = name.split('.').pop().toLowerCase();
  for (const [type, exts] of Object.entries(FILE_TYPES)) {
    if (exts.includes(ext)) return type;
  }
  return 'generic';
}

/* ── Format bytes ─────────────────────────────────────── */
function fmtBytes(b) {
  if (b <= 0) return '0 B';
  const units = ['B','KB','MB','GB','TB'];
  const i = Math.min(Math.floor(Math.log(b) / Math.log(1024)), 4);
  return (b / Math.pow(1024, i)).toFixed(i ? 1 : 0) + ' ' + units[i];
}

/* ── Manifest & file list ─────────────────────────────── */
let lastCount = 0;
let cachedFiles = [];
let lastManifestSig = '';
let manifestPollTimer = null;

function escHtml(s) {
  return String(s).replace(/[&<>"']/g, c => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  }[c]));
}

function heroWordForCount(n) {
  return n === 1 ? t('heroWord') : t('heroWordPlural');
}

function renderFileListButtons() {
  // update download button text without re-rendering the whole list
  document.querySelectorAll('.btn-dl').forEach(btn => {
    btn.textContent = t('btnDownload');
  });
}

async function submitPin() {
  const input = document.getElementById('pinInput');
  const errEl = document.getElementById('pinErr');
  errEl.textContent = '';
  try {
    const res = await fetch('/auth', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ pin: input.value.trim() }),
    });
    if (!res.ok) {
      errEl.textContent = t('pinWrong');
      return;
    }
    document.getElementById('pinGate').classList.remove('visible');
    document.getElementById('mainContent').style.display = '';
    await loadManifest();
  } catch (_) {
    errEl.textContent = t('pinWrong');
  }
}

async function loadManifest(isPoll = false) {
  if (isPoll && document.visibilityState === 'hidden') return;
  if (isPoll && document.getElementById('pinGate').classList.contains('visible')) return;
  try {
    const res = await fetch('/manifest', { cache: 'no-store' });
    if (res.status === 401) {
      if (isPoll && uploadInProgress) return;
      document.getElementById('mainContent').style.display = 'none';
      document.getElementById('pinGate').classList.add('visible');
      document.getElementById('pinInput').focus();
      return;
    }
    if (!res.ok) throw new Error(res.statusText);
    document.getElementById('pinGate').classList.remove('visible');
    document.getElementById('mainContent').style.display = '';
    const data = await res.json();

    document.getElementById('skeletonLoader').style.display = 'none';

    const files = data.files || [];
    const sig = `${data.deviceName || ''}|${files.map(f => `${f.id}:${f.name}:${f.size}`).join(',')}`;
    if (isPoll && sig === lastManifestSig) return;
    lastManifestSig = sig;
    cachedFiles = files;
    lastCount   = files.length;

    // Sender
    if (data.deviceName) {
      document.getElementById('senderName').textContent = data.deviceName;
      document.getElementById('heroSender').style.display = 'inline-flex';
      const avatar = document.getElementById('deviceAvatar');
      const letter = String(data.deviceName).trim().charAt(0);
      avatar.textContent = letter ? letter.toUpperCase() : 'F';
    }
    document.getElementById('heroCount').textContent = lastCount;
    document.getElementById('heroWord').textContent  = heroWordForCount(lastCount);

    if (files.length === 0) {
      document.getElementById('btnDownloadAll').style.display = 'none';
      document.getElementById('fileList').innerHTML =
        `<div class="empty-state"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8z"/><path d="M14 2v6h6"/></svg><span>${t('noFiles')}</span></div>`;
      return;
    }

    // Only offer "Download all as ZIP" when there are multiple files;
    // a single large video should be downloaded directly via its row button.
    document.getElementById('btnDownloadAll').style.display = files.length > 1 ? 'flex' : 'none';

    document.getElementById('fileList').innerHTML = files.map(f => {
      const type = getFileType(f.name);
      const safeName = escHtml(f.name);
      const safeId = encodeURIComponent(f.id);
      return `
        <div class="file-item">
          <div class="file-icon type-${type}">${SVG_ICONS[type]}</div>
          <div class="file-info">
            <div class="file-name" title="${safeName}">${safeName}</div>
            <div class="file-size">${fmtBytes(f.size)}</div>
          </div>
          <a href="/download/${safeId}" class="btn-dl" download="${safeName}">${t('btnDownload')}</a>
        </div>`;
    }).join('');

  } catch (err) {
    document.getElementById('skeletonLoader').style.display = 'none';
    if (!isPoll || !lastManifestSig) {
      document.getElementById('fileList').innerHTML =
        `<div class="empty-state is-error"><span>${t('loadError')}</span></div>`;
    }
    console.error('manifest load error:', err);
  }
}

/* ── Upload ───────────────────────────────────────────── */
function setProgress(loaded, total) {
  const pct = total > 0 ? Math.min(100, Math.round((loaded / total) * 100)) : 0;
  document.getElementById('progressPct').textContent = pct + '%';
  document.getElementById('progressBar').style.width = pct + '%';
}

function resetUpload() {
  uploadInProgress = false;
  document.getElementById('uploadSuccess').classList.remove('visible');
  document.getElementById('uploadQueue').innerHTML = '';
  document.getElementById('uploadQueue').classList.remove('visible');
  document.getElementById('speedRow').classList.remove('visible');
  document.getElementById('uploadZone').style.display = '';
  document.getElementById('fileInput').value = '';
  setProgress(0, 0);
}

async function handleFiles(files) {
  if (!files || files.length === 0 || uploadInProgress) return;
  uploadInProgress = true;

  document.getElementById('uploadZone').style.display = 'none';
  const queue    = document.getElementById('uploadQueue');
  const speedRow = document.getElementById('speedRow');
  queue.innerHTML = '';
  queue.classList.add('visible');
  speedRow.classList.add('visible');

  const list       = Array.from(files);
  const totalBytes = list.reduce((sum, f) => sum + (f.size || 0), 0);
  setProgress(0, totalBytes);

  // Build queue items
  const items = list.map((file, i) => {
    const id = `upl-${i}`;
    const safeName = escHtml(file.name);
    queue.insertAdjacentHTML('beforeend', `
      <div class="upload-item" id="${id}">
        <div class="upload-item-head">
          <span class="upload-item-name" title="${safeName}">${safeName}</span>
          <span class="upload-item-size">${fmtBytes(file.size)}</span>
          <span class="upload-item-status" id="${id}-status">${t('statusPending')}</span>
        </div>
        <div class="progress-track">
          <div class="progress-fill" id="${id}-bar" style="width:0%"></div>
        </div>
      </div>`);
    return { file, id };
  });

  let doneBytes = 0;
  let succeededCount = 0;
  let failedCount = 0;
  let authRequired = false;
  for (const { file, id } of items) {
    const outcome = await uploadFile(file, id, doneBytes, totalBytes);
    if (outcome === 'ok') {
      succeededCount++;
      doneBytes += file.size || 0;
    } else {
      failedCount++;
      if (outcome === 'auth') {
        authRequired = true;
        break;
      }
    }
    setProgress(doneBytes, totalBytes);
  }

  uploadInProgress = false;
  speedRow.classList.remove('visible');
  if (authRequired) {
    resetUpload();
    await loadManifest(false);
    return;
  }
  if (failedCount === 0 && succeededCount > 0) {
    setProgress(totalBytes, totalBytes);
    queue.classList.remove('visible');
    document.getElementById('uploadSuccess').classList.add('visible');
  } else {
    // Keep the queue visible so the user clearly sees which files failed/were declined,
    // and let them retry by revealing the upload zone again.
    document.getElementById('uploadZone').style.display = '';
    document.getElementById('fileInput').value = '';
  }
}

function uploadFile(file, id, baseBytes, totalBytes) {
  return new Promise((resolve) => {
    const row     = document.getElementById(id);
    const bar     = document.getElementById(`${id}-bar`);
    const status  = document.getElementById(`${id}-status`);
    const speedEl = document.getElementById('speedVal');

    const xhr = new XMLHttpRequest();
    xhr.open('POST', '/upload', true);
    xhr.setRequestHeader('x-file-name', encodeURIComponent(file.name));

    let startTime  = Date.now();
    let lastLoaded = 0;

    xhr.upload.onprogress = (e) => {
      if (!e.lengthComputable || !(e.total > 0)) return;
      row.classList.add('is-active');
      const pct = Math.min(100, Math.round((e.loaded / e.total) * 100));
      bar.style.width = pct + '%';
      status.textContent = pct + '%';
      setProgress(baseBytes + e.loaded, totalBytes);

      // Speed calculation (smoothed over 0.5s windows to avoid jittery ETAs)
      const now     = Date.now();
      const elapsed = (now - startTime) / 1000;
      const bytes   = e.loaded - lastLoaded;
      if (elapsed > 0.5 && bytes >= 0) {
        const speed = bytes / elapsed;
        speedEl.textContent = fmtBytes(speed) + '/s';
        lastLoaded = e.loaded;
        startTime  = now;
      }
    };

    xhr.onload = () => {
      row.classList.remove('is-active');
      if (xhr.status === 401) {
        status.textContent = t('statusFailed');
        status.classList.add('error');
        resolve('auth');
        return;
      }
      if (xhr.status === 403) {
        status.textContent = t('statusDeclined');
        status.classList.add('error');
        resolve('declined');
        return;
      }
      if (xhr.status >= 400 || xhr.status === 0) {
        status.textContent = t('statusFailed');
        status.classList.add('error');
        resolve('error');
        return;
      }
      bar.style.width = '100%';
      bar.classList.add('done');
      status.textContent = t('statusDone');
      status.classList.add('done');
      setProgress(baseBytes + (file.size || 0), totalBytes);
      resolve('ok');
    };
    xhr.onerror = () => {
      row.classList.remove('is-active');
      status.textContent = t('statusFailed');
      status.classList.add('error');
      resolve('error');
    };
    xhr.onabort = () => {
      row.classList.remove('is-active');
      status.textContent = t('statusFailed');
      status.classList.add('error');
      resolve('error');
    };
    xhr.send(file);
  });
}

/* ── Drag & Drop ──────────────────────────────────────── */
const zone = document.getElementById('uploadZone');

zone.addEventListener('dragover',  e => { e.preventDefault(); zone.classList.add('drag-over'); });
zone.addEventListener('dragleave', e => { zone.classList.remove('drag-over'); });
zone.addEventListener('drop', e => {
  e.preventDefault();
  zone.classList.remove('drag-over');
  handleFiles(e.dataTransfer.files);
});

/* ── Init ─────────────────────────────────────────────── */
applyTheme();
applyLang();
loadManifest(false);
manifestPollTimer = setInterval(() => loadManifest(true), 2000);
</script>
</body>
</html>
''';
