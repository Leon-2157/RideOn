/* ==========================================================================
   RideOn Landing Page — Interactive Controller (60fps Vanilla JS + Three.js)
   ========================================================================== */

(() => {
  'use strict';

  const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ------------------------------------------------------------------------
     1. Smart Auto-Hide Navbar & Adaptive Theme
     ------------------------------------------------------------------------ */
  const navbar = document.getElementById('navbar');
  const mobileToggle = document.getElementById('mobileToggle');
  const mobileDrawer = document.getElementById('mobileDrawer');
  const themedSections = Array.from(document.querySelectorAll('[data-nav-theme]'));

  let lastScrollY = window.scrollY;
  let navTicking = false;

  function updateNavbar() {
    const currentY = window.scrollY;
    const delta = currentY - lastScrollY;

    if (currentY <= 24) {
      navbar.classList.add('is-top');
      navbar.classList.remove('is-hidden');
    } else {
      navbar.classList.remove('is-top');
      if (delta > 6 && currentY > 96) {
        navbar.classList.add('is-hidden');
      } else if (delta < -4) {
        navbar.classList.remove('is-hidden');
      }
    }

    // Detect theme of section beneath navbar (y = 32px)
    const probeY = 32;
    let activeTheme = 'dark';
    for (const sec of themedSections) {
      const rect = sec.getBoundingClientRect();
      if (rect.top <= probeY && rect.bottom > probeY) {
        if (sec.classList.contains('transition-counter-section')) {
          const counterHeading = sec.querySelector('.counter-heading');
          const headingTop = counterHeading ? counterHeading.getBoundingClientRect().top : rect.bottom;
          activeTheme = headingTop <= 100 ? 'light' : 'dark';
        } else if (sec.classList.contains('developers-section')) {
          const devCard = sec.querySelector('.developers-card');
          if (devCard) {
            const cardRect = devCard.getBoundingClientRect();
            activeTheme = cardRect.top <= probeY && cardRect.bottom > probeY ? 'dark' : 'light';
          } else {
            activeTheme = 'light';
          }
        } else {
          activeTheme = sec.getAttribute('data-nav-theme') || 'dark';
        }
        break;
      }
    }

    if (activeTheme === 'light') {
      navbar.classList.remove('is-dark-nav');
      navbar.classList.add('is-light-nav');
    } else {
      navbar.classList.remove('is-light-nav');
      navbar.classList.add('is-dark-nav');
    }

    lastScrollY = currentY;
    navTicking = false;
  }

  window.addEventListener(
    'scroll',
    () => {
      if (!navTicking) {
        window.requestAnimationFrame(updateNavbar);
        navTicking = true;
      }
    },
    { passive: true }
  );
  updateNavbar();

  if (mobileToggle && mobileDrawer) {
    mobileToggle.addEventListener('click', () => {
      const expanded = mobileToggle.getAttribute('aria-expanded') === 'true';
      mobileToggle.setAttribute('aria-expanded', String(!expanded));
      mobileDrawer.setAttribute('aria-hidden', String(expanded));
      mobileDrawer.classList.toggle('is-open', !expanded);
    });

    mobileDrawer.querySelectorAll('a').forEach((link) => {
      link.addEventListener('click', () => {
        mobileToggle.setAttribute('aria-expanded', 'false');
        mobileDrawer.setAttribute('aria-hidden', 'true');
        mobileDrawer.classList.remove('is-open');
      });
    });
  }

  /* ------------------------------------------------------------------------
     2. Hero Crossfade Slideshow (4.5s interval)
     ------------------------------------------------------------------------ */
  const heroSlides = Array.from(document.querySelectorAll('.hero-slide'));
  if (heroSlides.length > 1 && !prefersReducedMotion) {
    let activeSlide = 0;
    window.setInterval(() => {
      heroSlides[activeSlide].classList.remove('is-active');
      activeSlide = (activeSlide + 1) % heroSlides.length;
      heroSlides[activeSlide].classList.add('is-active');
    }, 4500);
  }

  /* ------------------------------------------------------------------------
     3. IntersectionObserver Scroll Reveals (Sections, Chat, Rising Cards)
     ------------------------------------------------------------------------ */
  const revealNodes = document.querySelectorAll('[data-reveal]');
  const devRevealNodes = document.querySelectorAll('[data-dev-reveal]');
  const risingStage = document.getElementById('risingCardsStage');
  const chatContainer = document.getElementById('chatRevealContainer');

  if ('IntersectionObserver' in window) {
    const revealObserver = new IntersectionObserver(
      (entries, observer) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-visible');
            observer.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.14, rootMargin: '0px 0px -40px 0px' }
    );

    revealNodes.forEach((el) => revealObserver.observe(el));
    devRevealNodes.forEach((el) => {
      if (prefersReducedMotion) {
        el.classList.add('is-visible');
      } else {
        revealObserver.observe(el);
      }
    });
    if (risingStage) revealObserver.observe(risingStage);

    const revealDownNodes = document.querySelectorAll('.reveal-down');
    if (revealDownNodes.length) {
      if (prefersReducedMotion) {
        revealDownNodes.forEach((el) => el.classList.add('is-visible'));
      } else {
        let pendingRevealCount = revealDownNodes.length;
        const markRevealVisible = (el) => {
          if (el.classList.contains('is-visible')) return;
          el.classList.add('is-visible');
          revealDownObserver.unobserve(el);
          pendingRevealCount -= 1;
          if (pendingRevealCount <= 0) {
            window.removeEventListener('scroll', onScrollSafetyCheck);
          }
        };

        const revealDownObserver = new IntersectionObserver(
          (entries) => {
            entries.forEach((entry) => {
              if (
                entry.isIntersecting ||
                entry.boundingClientRect.top < window.innerHeight * 0.95
              ) {
                markRevealVisible(entry.target);
              }
            });
          },
          { threshold: 0.14, rootMargin: '0px 0px -60px 0px' }
        );

        const revealVisibleOrPassed = () => {
          if (pendingRevealCount <= 0) return;
          const triggerBottom = window.innerHeight * 0.95;
          revealDownNodes.forEach((el) => {
            if (el.classList.contains('is-visible')) return;
            if (el.getBoundingClientRect().top < triggerBottom) {
              markRevealVisible(el);
            }
          });
        };

        let scrollSafetyTicking = false;
        const onScrollSafetyCheck = () => {
          if (scrollSafetyTicking || pendingRevealCount <= 0) return;
          scrollSafetyTicking = true;
          requestAnimationFrame(() => {
            scrollSafetyTicking = false;
            revealVisibleOrPassed();
          });
        };

        revealDownNodes.forEach((el) => {
          if (el.getBoundingClientRect().top < window.innerHeight * 0.95) {
            el.classList.add('is-visible');
            pendingRevealCount -= 1;
          } else {
            revealDownObserver.observe(el);
          }
        });

        if (pendingRevealCount > 0) {
          window.addEventListener('scroll', onScrollSafetyCheck, { passive: true });
          window.addEventListener('load', revealVisibleOrPassed, { once: true });
          window.addEventListener('hashchange', () => {
            requestAnimationFrame(revealVisibleOrPassed);
            setTimeout(revealVisibleOrPassed, 250);
          });
          document.querySelectorAll('a[href^="#"]').forEach((anchor) => {
            anchor.addEventListener('click', () => {
              setTimeout(revealVisibleOrPassed, 120);
              setTimeout(revealVisibleOrPassed, 450);
            });
          });
        }
      }
    }

    if (chatContainer) {
      const chatThread = document.getElementById('chatThread');
      const bubble1 = chatContainer.querySelector('[data-chat-step="1"]');
      const bubble2 = chatContainer.querySelector('[data-chat-step="2"]');
      const bubble3 = chatContainer.querySelector('[data-chat-step="3"]');
      const typing1 = chatContainer.querySelector('[data-typing-step="1"]');
      const typing2 = chatContainer.querySelector('[data-typing-step="2"]');
      const allRows = [bubble1, typing1, bubble2, typing2, bubble3].filter(Boolean);
      const staticBubbles = [bubble1, bubble2, bubble3].filter(Boolean);

      let chatTimers = [];
      let isChatRunning = false;

      const clearChatTimers = () => {
        chatTimers.forEach((id) => window.clearTimeout(id));
        chatTimers = [];
      };

      const resetChatThread = () => {
        if (chatThread) chatThread.classList.remove('is-fading-out');
        allRows.forEach((row) => {
          row.classList.remove('is-mounted', 'is-shown');
        });
      };

      const showChatRow = (row) => {
        if (!row) return;
        row.classList.add('is-mounted');
        window.requestAnimationFrame(() => {
          window.requestAnimationFrame(() => {
            row.classList.add('is-shown');
          });
        });
      };

      const hideChatRow = (row) => {
        if (!row) return;
        row.classList.remove('is-mounted', 'is-shown');
      };

      const runChatCycle = () => {
        clearChatTimers();
        resetChatThread();

        // Tahap 1 (0s): Bubble 1 pengguna muncul halus dari bawah
        showChatRow(bubble1);

        // Tahap 2 (1.3s): Indikator mengetik pertama muncul
        chatTimers.push(
          window.setTimeout(() => {
            showChatRow(typing1);
          }, 1300)
        );

        // Tahap 3 (2.8s): Ganti indikator mengetik dengan Bubble 2 RideOn Care
        chatTimers.push(
          window.setTimeout(() => {
            hideChatRow(typing1);
            showChatRow(bubble2);
          }, 2800)
        );

        // Tahap 4 (4.1s): Indikator mengetik kedua muncul di bawah Bubble 2
        chatTimers.push(
          window.setTimeout(() => {
            showChatRow(typing2);
          }, 4100)
        );

        // Tahap 5 (5.6s): Ganti dengan Bubble 3 + timestamp
        chatTimers.push(
          window.setTimeout(() => {
            hideChatRow(typing2);
            showChatRow(bubble3);
          }, 5600)
        );

        // Tahap 6: Diam 3.8 detik (9.4s), lalu fade-out 0.6s (10.0s) dan ulangi siklus
        chatTimers.push(
          window.setTimeout(() => {
            if (chatThread) chatThread.classList.add('is-fading-out');
          }, 9400)
        );

        chatTimers.push(
          window.setTimeout(() => {
            if (isChatRunning) {
              runChatCycle();
            }
          }, 10000)
        );
      };

      if (prefersReducedMotion) {
        staticBubbles.forEach((b) => {
          b.classList.add('is-mounted', 'is-shown');
        });
      } else {
        const chatObserver = new IntersectionObserver(
          (entries) => {
            entries.forEach((entry) => {
              if (entry.isIntersecting && !isChatRunning) {
                isChatRunning = true;
                runChatCycle();
              } else if (!entry.isIntersecting && isChatRunning) {
                isChatRunning = false;
                clearChatTimers();
                resetChatThread();
              }
            });
          },
          { threshold: 0.2 }
        );
        chatObserver.observe(chatContainer);
      }
    }
  } else {
    revealNodes.forEach((el) => el.classList.add('is-visible'));
    devRevealNodes.forEach((el) => el.classList.add('is-visible'));
    document.querySelectorAll('.reveal-down').forEach((el) => el.classList.add('is-visible'));
    if (risingStage) risingStage.classList.add('is-visible');
    if (chatContainer) {
      chatContainer.querySelectorAll('.chat-row[data-chat-step]').forEach((row) => {
        row.classList.add('is-mounted', 'is-shown');
      });
    }
  }

  /* ------------------------------------------------------------------------
     4. Live Activity Counter & Stacked Glass Pill Toggle
     ------------------------------------------------------------------------ */
  const liveCounterEl = document.getElementById('liveCounter');
  const activityStack = document.getElementById('activityStack');

  let liveCount = 149412;
  if (liveCounterEl) {
    liveCounterEl.textContent = liveCount.toLocaleString('en-US');
    window.setInterval(() => {
      liveCount += Math.floor(Math.random() * 3) + 1;
      liveCounterEl.textContent = liveCount.toLocaleString('en-US');
    }, 2200);
  }

  if (activityStack) {
    const firstPill = activityStack.querySelector('.activity-row--1');
    const syncActivityStackMetrics = () => {
      if (!firstPill) return;
      const pillHeight = firstPill.offsetHeight;
      if (pillHeight > 0) {
        activityStack.style.setProperty('--pill-h', `${pillHeight}px`);
        activityStack.style.setProperty('--pill-gap', '12px');
      }
    };

    syncActivityStackMetrics();
    window.addEventListener('load', syncActivityStackMetrics);
    window.addEventListener('resize', syncActivityStackMetrics, { passive: true });
    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(syncActivityStackMetrics);
    }

    const toggleActivityStack = () => {
      const isExpanded = activityStack.classList.toggle('is-expanded');
      activityStack.setAttribute('aria-expanded', isExpanded ? 'true' : 'false');
    };

    activityStack.addEventListener('click', toggleActivityStack);
    activityStack.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        toggleActivityStack();
      }
    });
  }

  /* ------------------------------------------------------------------------
     5. Interactive Fare Simulator & 10-Bar Chart
     ------------------------------------------------------------------------ */
  const simTabs = Array.from(document.querySelectorAll('.sim-tab'));
  const simSlider = document.getElementById('simSlider');
  const simPrice = document.getElementById('simPrice');
  const simDistanceLabel = document.getElementById('simDistanceLabel');
  const simDurationLabel = document.getElementById('simDurationLabel');
  const simBarSpans = Array.from(document.querySelectorAll('#simBars .sim-bar span'));

  const fareConfig = {
    motor: { base: 6000, perKm: 2300, minPerKm: 2.3 },
    mobil: { base: 11000, perKm: 4200, minPerKm: 2.8 },
    send: { base: 7500, perKm: 2500, minPerKm: 2.5 }
  };

  let activeService = 'motor';

  function formatRupiah(amount) {
    const rounded = Math.round(amount / 500) * 500;
    return 'Rp ' + rounded.toLocaleString('id-ID');
  }

  function updateSimulator() {
    if (!simSlider) return;
    const km = parseInt(simSlider.value, 10);
    const cfg = fareConfig[activeService];
    const total = cfg.base + (km - 1) * cfg.perKm;
    const duration = Math.max(4, Math.round(km * cfg.minPerKm + 2));

    if (simPrice) simPrice.textContent = formatRupiah(total);
    if (simDistanceLabel) simDistanceLabel.textContent = `${km} km`;
    if (simDurationLabel) simDurationLabel.textContent = `${duration} mnt`;

    const ratio = (km - 1) / 19;
    const activeBars = Math.max(1, Math.round(ratio * (simBarSpans.length - 1)) + 1);
    const serviceBoost = activeService === 'mobil' ? 4 : activeService === 'send' ? 2 : 0;

    simBarSpans.forEach((bar, index) => {
      const t = index / (simBarSpans.length - 1);
      const steepCurve = 24 + Math.pow(t, 1.32) * 76;
      const dynamicLift = index < activeBars ? ratio * 3 + serviceBoost * 0.4 : 0;
      const heightPct = Math.max(24, Math.min(100, steepCurve + dynamicLift));
      bar.style.height = `${heightPct.toFixed(1)}%`;
      bar.classList.toggle('is-active', index < activeBars);
    });
  }

  simTabs.forEach((tab) => {
    tab.addEventListener('click', () => {
      simTabs.forEach((t) => {
        t.classList.remove('is-active');
        t.setAttribute('aria-selected', 'false');
      });
      tab.classList.add('is-active');
      tab.setAttribute('aria-selected', 'true');
      activeService = tab.getAttribute('data-service') || 'motor';
      updateSimulator();
    });
  });

  if (simSlider) {
    simSlider.addEventListener('input', updateSimulator);
    updateSimulator();
  }

  /* ------------------------------------------------------------------------
     6. FAQ Accordion
     ------------------------------------------------------------------------ */
  const faqItems = Array.from(document.querySelectorAll('.faq-item'));
  faqItems.forEach((item) => {
    const trigger = item.querySelector('.faq-trigger');
    if (!trigger) return;

    trigger.addEventListener('click', () => {
      const isOpen = item.classList.contains('is-open');
      faqItems.forEach((other) => {
        other.classList.remove('is-open');
        const otherTrigger = other.querySelector('.faq-trigger');
        if (otherTrigger) otherTrigger.setAttribute('aria-expanded', 'false');
      });

      if (!isOpen) {
        item.classList.add('is-open');
        trigger.setAttribute('aria-expanded', 'true');
      }
    });
  });

  /* ------------------------------------------------------------------------
     7. Modals: Download APK Simulation & Partner Requirements
     ------------------------------------------------------------------------ */
  const downloadModal = document.getElementById('downloadModal');
  const closeDownloadModal = document.getElementById('closeDownloadModal');
  const downloadModalVersion = document.getElementById('downloadModalVersion');
  const downloadModalTitle = document.getElementById('downloadModalTitle');
  const downloadModalDesc = document.getElementById('downloadModalDesc');
  const downloadProgressBar = document.getElementById('downloadProgressBar');
  const downloadProgressText = document.getElementById('downloadProgressText');
  const downloadSizeText = document.getElementById('downloadSizeText');
  const doneDownloadBtn = document.getElementById('doneDownloadBtn');

  let downloadTimer = null;

  const apkDownloadMap = {
    'RideOn Customer': '/downloads/rideon-customer-arm64.apk?v=12',
    'RideOn Driver': '/downloads/rideon-driver-arm64.apk?v=12',
    'RideOn Toko': '/downloads/rideon-toko-arm64.apk?v=11'
  };

  function triggerRealApkDownload(url, filename) {
    const link = document.createElement('a');
    link.href = url;
    link.setAttribute('download', filename);
    link.style.display = 'none';
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }

  function openDownloadModal(app, version, size) {
    if (!downloadModal) return;
    if (downloadTimer) window.clearInterval(downloadTimer);

    const downloadUrl = apkDownloadMap[app] || '/downloads/rideon-customer-arm64.apk?v=12';
    const filename = (downloadUrl.split('?')[0].split('/').pop()) || 'rideon.apk';

    downloadModalVersion.textContent = `${version} · Android APK`;
    downloadModalTitle.textContent = `Mengunduh ${app}`;
    downloadModalDesc.textContent = `Memulai unduhan paket instalasi resmi (${size})...`;
    downloadSizeText.textContent = size;
    downloadProgressBar.style.width = '0%';
    downloadProgressText.textContent = '0%';
    doneDownloadBtn.disabled = true;
    downloadModal.hidden = false;

    triggerRealApkDownload(downloadUrl, filename);

    let pct = 0;
    downloadTimer = window.setInterval(() => {
      pct += Math.floor(Math.random() * 18) + 15;
      if (pct >= 100) {
        pct = 100;
        window.clearInterval(downloadTimer);
        downloadTimer = null;
        downloadModalDesc.textContent = `Unduhan ${app} (${version}) telah dimulai di browser Anda. Buka file APK dari folder Download untuk memasang.`;
        doneDownloadBtn.disabled = false;
      }
      downloadProgressBar.style.width = `${pct}%`;
      downloadProgressText.textContent = `${pct}%`;
    }, 150);
  }

  function closeDownload() {
    if (!downloadModal) return;
    if (downloadTimer) {
      window.clearInterval(downloadTimer);
      downloadTimer = null;
    }
    downloadModal.hidden = true;
  }

  document.querySelectorAll('.js-download-apk').forEach((btn) => {
    btn.addEventListener('click', () => {
      const app = btn.getAttribute('data-app') || 'RideOn';
      const version = btn.getAttribute('data-version') || 'v1.0.0';
      const size = btn.getAttribute('data-size') || '62.7 MB';
      openDownloadModal(app, version, size);
    });
  });

  if (closeDownloadModal) closeDownloadModal.addEventListener('click', closeDownload);
  if (doneDownloadBtn) doneDownloadBtn.addEventListener('click', closeDownload);
  if (downloadModal) {
    downloadModal.addEventListener('click', (e) => {
      if (e.target === downloadModal) closeDownload();
    });
  }

  // Partner Modal
  const partnerModal = document.getElementById('partnerModal');
  const partnerModalCard = document.getElementById('partnerModalCard');
  const closePartnerModal = document.getElementById('closePartnerModal');
  const partnerTabs = Array.from(document.querySelectorAll('.partner-tab'));
  const partnerPanelDriver = document.getElementById('partnerPanelDriver');
  const partnerPanelToko = document.getElementById('partnerPanelToko');
  const partnerActionBtn = document.getElementById('partnerActionBtn');

  let activePartnerTab = 'driver';

  const partnerDownloadConfig = {
    driver: {
      label: 'Download APK RideOn Driver',
      app: 'RideOn Driver',
      version: 'v1.0.0',
      size: '90.9 MB'
    },
    toko: {
      label: 'Download APK RideOn Toko',
      app: 'RideOn Toko',
      version: 'v1.0.0',
      size: '57.6 MB'
    }
  };

  function setPartnerTab(tabName) {
    activePartnerTab = tabName === 'toko' ? 'toko' : 'driver';
    partnerTabs.forEach((t) => {
      const active = t.getAttribute('data-partner-tab') === activePartnerTab;
      t.classList.toggle('is-active', active);
      t.setAttribute('aria-selected', String(active));
    });
    if (partnerPanelDriver) partnerPanelDriver.classList.toggle('is-active', activePartnerTab === 'driver');
    if (partnerPanelToko) partnerPanelToko.classList.toggle('is-active', activePartnerTab === 'toko');
    if (partnerModalCard) partnerModalCard.classList.toggle('is-toko', activePartnerTab === 'toko');
    if (partnerActionBtn) {
      partnerActionBtn.textContent = partnerDownloadConfig[activePartnerTab].label;
    }
  }

  function openPartner(tabName) {
    setPartnerTab(tabName);
    if (!partnerModal) return;
    partnerModal.hidden = false;
    void partnerModal.offsetWidth;
    partnerModal.classList.add('is-open');
  }

  function closePartner() {
    if (!partnerModal) return;
    partnerModal.classList.remove('is-open');
    partnerModal.hidden = true;
  }

  document.querySelectorAll('.js-open-partner').forEach((btn) => {
    btn.addEventListener('click', () => {
      const tab = btn.getAttribute('data-tab') || 'driver';
      openPartner(tab);
    });
  });

  partnerTabs.forEach((tab) => {
    tab.addEventListener('click', () => {
      setPartnerTab(tab.getAttribute('data-partner-tab') || 'driver');
    });
  });

  if (partnerActionBtn) {
    partnerActionBtn.addEventListener('click', () => {
      const cfg = partnerDownloadConfig[activePartnerTab] || partnerDownloadConfig.driver;
      closePartner();
      openDownloadModal(cfg.app, cfg.version, cfg.size);
    });
  }

  if (closePartnerModal && partnerModal) {
    closePartnerModal.addEventListener('click', closePartner);
    partnerModal.addEventListener('click', (e) => {
      if (e.target === partnerModal) closePartner();
    });
  }

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      closeDownload();
      closePartner();
    }
  });

  /* ------------------------------------------------------------------------
     8. Interactive 360° 3D Photorealistic Earth Globe (Three.js)
     ------------------------------------------------------------------------ */
  function initGlobe() {
    const container = document.getElementById('globeContainer');
    const canvas = document.getElementById('globeCanvas');
    if (!container || !canvas || typeof window.THREE === 'undefined') return;

    const THREE = window.THREE;
    const width = Math.max(container.clientWidth, window.innerWidth);
    const height = Math.max(container.clientHeight, window.innerHeight);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(40, width / height, 0.1, 100);
    const earthRadius = 2.0;
    const globeGroup = new THREE.Group();
    scene.add(globeGroup);

    function updateCameraFraming(w, h) {
      const safeW = Math.max(1, w);
      const safeH = Math.max(1, h);
      const aspect = safeW / safeH;
      camera.aspect = aspect;

      if (aspect >= 1.0) {
        camera.position.set(0, 0, 4.95);
        globeGroup.position.y = -0.39;
      } else {
        const tanHalfFov = Math.tan((40 * Math.PI) / 360);
        const minZ = (earthRadius * 1.02 / 0.88) / (tanHalfFov * aspect);
        camera.position.set(0, 0, Math.max(4.95, minZ));
        globeGroup.position.y = 0.05;
      }
      camera.updateProjectionMatrix();
    }

    updateCameraFraming(width, height);

    const renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: true,
      alpha: true,
      powerPreference: 'high-performance'
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(width, height, false);
    if ('outputColorSpace' in renderer && THREE.SRGBColorSpace) {
      renderer.outputColorSpace = THREE.SRGBColorSpace;
    }
    if ('ACESFilmicToneMapping' in THREE) {
      renderer.toneMapping = THREE.ACESFilmicToneMapping;
      renderer.toneMappingExposure = 1.06;
    }

    // Moody desaturated lighting: soft top-left-front key light, gentle lavender ambient/hemi so continent details remain readable
    const ambientLight = new THREE.AmbientLight(0x252138, 0.42);
    scene.add(ambientLight);

    const hemiLight = new THREE.HemisphereLight(0xc9c2f0, 0x09080f, 0.35);
    scene.add(hemiLight);

    const sunLight = new THREE.DirectionalLight(0xf5f3ff, 2.25);
    sunLight.position.set(-2.2, 3.2, 4.2);
    scene.add(sunLight);

    // Moody procedural fallback textures (rendered immediately & kept if CDN fails)
    function createFallbackTextures() {
      const w = 1024;
      const h = 512;
      const dayCanvas = document.createElement('canvas');
      dayCanvas.width = w;
      dayCanvas.height = h;
      const dCtx = dayCanvas.getContext('2d');

      const nightCanvas = document.createElement('canvas');
      nightCanvas.width = w;
      nightCanvas.height = h;
      const nCtx = nightCanvas.getContext('2d');

      // Deep dark ocean fallback (#060912)
      const oceanGrad = dCtx.createLinearGradient(0, 0, 0, h);
      oceanGrad.addColorStop(0, '#090d1a');
      oceanGrad.addColorStop(0.5, '#060912');
      oceanGrad.addColorStop(1, '#090d1a');
      dCtx.fillStyle = oceanGrad;
      dCtx.fillRect(0, 0, w, h);

      nCtx.fillStyle = '#000000';
      nCtx.fillRect(0, 0, w, h);

      const toXY = (lon, lat) => [((lon + 180) / 360) * w, ((90 - lat) / 180) * h];
      const landmasses = [
        [[95, 5], [98, 3], [104, -2], [106, -6], [103, -6], [97, 0]],
        [[105.5, -6.2], [114.4, -7.8], [114.2, -8.7], [106, -7.2]],
        [[109, 1.5], [117.5, 4.5], [118.5, -2.5], [114, -3.5], [110, -2.5]],
        [[119, 1.5], [125, 1.8], [123, -4.5], [119.5, -5.2]],
        [[131, -1.5], [141, -2.5], [141, -8.5], [135, -5.5]],
        [[98, 20], [108, 21], [109, 12], [104, 1.3], [100, 5], [97, 14]],
        [[70, 25], [80, 8], [92, 22], [122, 32], [128, 42], [105, 50], [75, 42]],
        [[114, -22], [130, -12], [142, -11], [153, -27], [146, -38], [130, -32], [115, -34]],
        [[-10, 36], [30, 36], [42, 12], [35, -26], [18, -34], [10, -5], [-16, 15]],
        [[-10, 37], [30, 60], [60, 58], [55, 36], [12, 44]],
        [[-125, 50], [-65, 46], [-80, 25], [-105, 20], [-122, 38]],
        [[-80, 10], [-36, -6], [-54, -34], [-72, -52], [-78, -12]]
      ];

      dCtx.fillStyle = '#4c443d';
      dCtx.strokeStyle = 'rgba(220, 238, 255, 0.08)';
      dCtx.lineWidth = 1;
      landmasses.forEach((poly) => {
        dCtx.beginPath();
        poly.forEach(([lon, lat], i) => {
          const [x, y] = toXY(lon, lat);
          if (i === 0) dCtx.moveTo(x, y);
          else dCtx.lineTo(x, y);
        });
        dCtx.closePath();
        dCtx.fill();
        dCtx.stroke();
      });

      const cityHubs = [
        [106.8, -6.2, 3.6], [107.6, -6.9, 2.5], [112.7, -7.2, 2.8], [110.4, -7.0, 2.2],
        [98.7, 3.6, 2.4], [119.4, -5.1, 2.2], [115.2, -8.6, 2.2], [103.8, 1.3, 3.0],
        [100.5, 13.7, 2.6], [121.0, 14.6, 2.4], [106.7, 10.8, 2.2], [114.2, 22.3, 2.8],
        [121.5, 31.2, 2.8], [139.7, 35.7, 3.0], [127.0, 37.5, 2.4], [72.8, 19.1, 2.4],
        [151.2, -33.8, 2.2], [2.3, 48.8, 2.2], [-0.1, 51.5, 2.2], [-74.0, 40.7, 2.4]
      ];

      cityHubs.forEach(([lon, lat, r]) => {
        const [x, y] = toXY(lon, lat);
        const grad = nCtx.createRadialGradient(x, y, 0, x, y, r * 3.2);
        grad.addColorStop(0, 'rgba(255, 232, 185, 0.95)');
        grad.addColorStop(0.4, 'rgba(255, 200, 130, 0.45)');
        grad.addColorStop(1, 'rgba(255, 200, 130, 0)');
        nCtx.fillStyle = grad;
        nCtx.beginPath();
        nCtx.arc(x, y, r * 3.2, 0, Math.PI * 2);
        nCtx.fill();
      });

      const dayTex = new THREE.CanvasTexture(dayCanvas);
      const nightTex = new THREE.CanvasTexture(nightCanvas);
      if (THREE.SRGBColorSpace) {
        dayTex.colorSpace = THREE.SRGBColorSpace;
        nightTex.colorSpace = THREE.SRGBColorSpace;
      }
      return { dayTex, nightTex };
    }

    // Soft wispy procedural cloud texture for misty atmospheric veil
    function createCloudTexture() {
      const w = 1024;
      const h = 512;
      const cCanvas = document.createElement('canvas');
      cCanvas.width = w;
      cCanvas.height = h;
      const ctx = cCanvas.getContext('2d');
      ctx.clearRect(0, 0, w, h);

      for (let i = 0; i < 240; i++) {
        const x = (Math.sin(i * 12.9898 + 1.3) * 0.5 + 0.5) * w;
        const y = (Math.cos(i * 78.233 + 0.7) * 0.5 + 0.5) * h;
        const rx = 34 + (i % 9) * 18;
        const ry = 10 + (i % 6) * 6;
        const grad = ctx.createRadialGradient(x, y, 0, x, y, rx);
        grad.addColorStop(0, 'rgba(244, 249, 255, 0.26)');
        grad.addColorStop(0.45, 'rgba(220, 236, 252, 0.14)');
        grad.addColorStop(1, 'rgba(200, 224, 248, 0)');
        ctx.save();
        ctx.translate(x, y);
        ctx.rotate(((i % 11) - 5) * 0.06);
        ctx.scale(1, ry / rx);
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.arc(0, 0, rx, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }
      const tex = new THREE.CanvasTexture(cCanvas);
      tex.wrapS = THREE.RepeatWrapping;
      return tex;
    }

    // Soft radial glow texture for micro-glow city halos & light comets
    function createRadialGlowTexture(innerRgba, midRgba) {
      const size = 128;
      const gCanvas = document.createElement('canvas');
      gCanvas.width = size;
      gCanvas.height = size;
      const ctx = gCanvas.getContext('2d');
      const half = size * 0.5;
      const grad = ctx.createRadialGradient(half, half, 0, half, half, half);
      grad.addColorStop(0, innerRgba);
      grad.addColorStop(0.32, midRgba);
      grad.addColorStop(1, 'rgba(198, 188, 255, 0)');
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, size, size);
      return new THREE.CanvasTexture(gCanvas);
    }

    const fallback = createFallbackTextures();
    const cloudFallbackTex = createCloudTexture();
    const microHaloTex = createRadialGlowTexture('rgba(250, 246, 240, 0.85)', 'rgba(198, 188, 255, 0.42)');
    const cometGlowTex = createRadialGlowTexture('rgba(250, 246, 240, 1.0)', 'rgba(198, 188, 255, 0.55)');

    // Moody desaturated earthy-matte Earth material
    const earthGeo = new THREE.SphereGeometry(earthRadius, 64, 64);
    const earthMat = new THREE.MeshStandardMaterial({
      map: fallback.dayTex,
      bumpMap: fallback.dayTex,
      bumpScale: 0.015,
      color: new THREE.Color('#9c948c'),
      roughness: 0.92,
      metalness: 0.06
    });

    const earthMesh = new THREE.Mesh(earthGeo, earthMat);
    globeGroup.add(earthMesh);

    // Subtle wispy cloud layer (kept restrained for moody dark tone)
    const cloudGeo = new THREE.SphereGeometry(earthRadius * 1.01, 64, 64);
    const cloudMat = new THREE.MeshStandardMaterial({
      map: cloudFallbackTex,
      color: 0xdceeff,
      roughness: 0.95,
      metalness: 0.0,
      transparent: true,
      opacity: 0.16,
      depthWrite: false
    });
    const cloudMesh = new THREE.Mesh(cloudGeo, cloudMat);
    globeGroup.add(cloudMesh);

    // Helper to desaturate and darken satellite marble texture into moody #060912 ocean + muted earthy land
    function createMoodyEarthTexture(img) {
      const w = img.width || 2048;
      const h = img.height || 1024;
      const tCanvas = document.createElement('canvas');
      tCanvas.width = w;
      tCanvas.height = h;
      const ctx = tCanvas.getContext('2d');
      ctx.drawImage(img, 0, 0, w, h);
      try {
        const imgData = ctx.getImageData(0, 0, w, h);
        const d = imgData.data;
        for (let i = 0; i < d.length; i += 4) {
          const r = d[i];
          const g = d[i + 1];
          const b = d[i + 2];
          // Detect ocean-dominant pixels vs landmass
          const isOcean = b > r + 10 && b > g + 4;
          if (isOcean) {
            // Deep dark ocean near #060912
            const lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
            d[i] = Math.round(6 + lum * 12);
            d[i + 1] = Math.round(9 + lum * 18);
            d[i + 2] = Math.round(18 + lum * 32);
          } else {
            // Desaturated muted earthy brown-gray landmass
            const gray = 0.32 * r + 0.45 * g + 0.23 * b;
            const mr = gray * 0.62 + r * 0.22;
            const mg = gray * 0.58 + g * 0.18;
            const mb = gray * 0.52 + b * 0.14;
            d[i] = Math.min(255, Math.round(mr * 0.72));
            d[i + 1] = Math.min(255, Math.round(mg * 0.68));
            d[i + 2] = Math.min(255, Math.round(mb * 0.64));
          }
        }
        ctx.putImageData(imgData, 0, 0);
      } catch (_) {
        // Fallback if canvas tainted
      }
      const moodyTex = new THREE.CanvasTexture(tCanvas);
      if (THREE.SRGBColorSpace) moodyTex.colorSpace = THREE.SRGBColorSpace;
      moodyTex.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
      return moodyTex;
    }

    // Load satellite textures with crossOrigin='anonymous'
    const texLoader = new THREE.TextureLoader();
    texLoader.setCrossOrigin('anonymous');

    texLoader.load(
      'https://unpkg.com/three-globe/example/img/earth-blue-marble.jpg',
      (tex) => {
        const moodyTex = createMoodyEarthTexture(tex.image);
        earthMat.map = moodyTex;
        earthMat.color.setHex(0xffffff);
        earthMat.needsUpdate = true;
      },
      undefined,
      () => { /* keep procedural fallback */ }
    );

    texLoader.load(
      'https://unpkg.com/three-globe/example/img/earth-topology.png',
      (tex) => {
        tex.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
        earthMat.bumpMap = tex;
        earthMat.bumpScale = 0.015;
        earthMat.needsUpdate = true;
      },
      undefined,
      () => { /* keep procedural bump fallback */ }
    );

    // Ultra-smooth Fresnel atmosphere rim light (soft RideOn lavender #C6BCFF / #B6AAFA, left & upper dome)
    const rimVertexShader = `
      varying vec3 vNormal;
      varying vec3 vViewDir;
      varying vec3 vLocalDir;
      void main() {
        vNormal = normalize(normalMatrix * normal);
        vLocalDir = normalize((modelMatrix * vec4(normal, 0.0)).xyz);
        vec4 mvPosition = modelViewMatrix * vec4(position, 1.0);
        vViewDir = normalize(-mvPosition.xyz);
        gl_Position = projectionMatrix * mvPosition;
      }
    `;

    // Outer soft atmospheric scatter (BackSide, misty exponential falloff, zero hard edge)
    const atmosGeo = new THREE.SphereGeometry(earthRadius * 1.064, 64, 64);
    const atmosMat = new THREE.ShaderMaterial({
      vertexShader: rimVertexShader,
      fragmentShader: `
        varying vec3 vNormal;
        varying vec3 vViewDir;
        varying vec3 vLocalDir;
        void main() {
          float ndotv = clamp(-dot(normalize(vNormal), normalize(vViewDir)), 0.0, 1.0);
          float edge = clamp(ndotv / 0.36, 0.0, 1.0);
          float falloff = exp(-pow(1.0 - edge, 1.85) * 3.6) * smoothstep(0.0, 0.45, edge);
          float dirMask = smoothstep(-0.55, 0.80, dot(normalize(vLocalDir), normalize(vec3(-0.58, 0.72, 0.22))));
          float intensity = falloff * mix(0.08, 0.52, dirMask);
          vec3 rideonPurple = vec3(0.776, 0.737, 1.0);  // #C6BCFF
          gl_FragColor = vec4(rideonPurple * intensity, intensity);
        }
      `,
      blending: THREE.AdditiveBlending,
      side: THREE.BackSide,
      transparent: true,
      depthWrite: false
    });
    globeGroup.add(new THREE.Mesh(atmosGeo, atmosMat));

    // Inner silky surface Fresnel rim (FrontSide) for calm, diffused lavender glow along left & top limb
    const innerRimGeo = new THREE.SphereGeometry(earthRadius * 1.006, 64, 64);
    const innerRimMat = new THREE.ShaderMaterial({
      vertexShader: rimVertexShader,
      fragmentShader: `
        varying vec3 vNormal;
        varying vec3 vViewDir;
        varying vec3 vLocalDir;
        void main() {
          float fresnel = 1.0 - clamp(dot(normalize(vNormal), normalize(vViewDir)), 0.0, 1.0);
          float smoothRim = pow(fresnel, 2.35) * smoothstep(0.08, 0.90, fresnel);
          float dirMask = smoothstep(-0.55, 0.80, dot(normalize(vLocalDir), normalize(vec3(-0.58, 0.72, 0.22))));
          float intensity = smoothRim * mix(0.08, 0.52, dirMask);
          vec3 softLavender = vec3(0.714, 0.667, 0.980); // #B6AAFA
          vec3 rideonPurple = vec3(0.776, 0.737, 1.0);   // #C6BCFF
          vec3 col = mix(softLavender, rideonPurple, smoothstep(0.25, 0.85, fresnel));
          gl_FragColor = vec4(col * intensity, intensity);
        }
      `,
      blending: THREE.AdditiveBlending,
      side: THREE.FrontSide,
      transparent: true,
      depthWrite: false
    });
    globeGroup.add(new THREE.Mesh(innerRimGeo, innerRimMat));

    // Convert lat/lon to 3D Cartesian on sphere
    function latLonToVec3(lat, lon, r = earthRadius) {
      const phi = (90 - lat) * (Math.PI / 180);
      const theta = (lon + 180) * (Math.PI / 180);
      return new THREE.Vector3(
        -r * Math.sin(phi) * Math.cos(theta),
        r * Math.cos(phi),
        r * Math.sin(phi) * Math.sin(theta)
      );
    }

    // Elegant luminous #C6BCFF routes & micro-glow city hubs across Indonesia & SEA
    const routes = [
      { from: [-6.2, 106.8], to: [-6.9, 107.6] },   // Jakarta -> Bandung
      { from: [-7.2, 112.7], to: [-7.9, 112.6] },   // Surabaya -> Malang
      { from: [-7.8, 110.3], to: [-7.0, 110.4] },   // Yogyakarta -> Semarang
      { from: [3.6, 98.7], to: [0.5, 101.4] },      // Medan -> Pekanbaru
      { from: [-5.1, 119.4], to: [1.5, 124.8] },    // Makassar -> Manado
      { from: [-8.6, 115.2], to: [-8.5, 116.1] },   // Denpasar -> Lombok
      { from: [1.3, 103.8], to: [-6.2, 106.8] }     // Singapore -> Jakarta
    ];

    const animatedComets = [];
    const pulseHalos = [];
    const addedCities = new Set();

    function createMicroGlowCity(lat, lon) {
      const key = `${lat.toFixed(2)},${lon.toFixed(2)}`;
      if (addedCities.has(key)) return;
      addedCities.add(key);

      const pos = latLonToVec3(lat, lon);

      // Tiny crisp #FAF6F0 core
      const coreGeo = new THREE.SphereGeometry(0.0072, 10, 10);
      const coreMat = new THREE.MeshBasicMaterial({
        color: 0xfaf6f0,
        transparent: true,
        opacity: 0.95
      });
      const core = new THREE.Mesh(coreGeo, coreMat);
      core.position.copy(pos).multiplyScalar(1.0035);
      globeGroup.add(core);

      // Soft radial #C6BCFF pulsing glow ring
      const haloGeo = new THREE.PlaneGeometry(0.064, 0.064);
      const haloMat = new THREE.MeshBasicMaterial({
        map: microHaloTex,
        color: 0xc6bcff,
        transparent: true,
        opacity: 0.45,
        blending: THREE.AdditiveBlending,
        side: THREE.DoubleSide,
        depthWrite: false
      });
      const halo = new THREE.Mesh(haloGeo, haloMat);
      halo.position.copy(pos).multiplyScalar(1.004);
      halo.lookAt(pos.clone().multiplyScalar(2));
      globeGroup.add(halo);

      pulseHalos.push({ mesh: halo, phase: Math.random() * Math.PI * 2 });
    }

    routes.forEach((r, idx) => {
      const start = latLonToVec3(r.from[0], r.from[1]);
      const end = latLonToVec3(r.to[0], r.to[1]);
      const dist = start.distanceTo(end);
      const arcHeight = earthRadius + Math.max(0.09, dist * 0.28);
      const mid = start.clone().add(end).multiplyScalar(0.5).normalize().multiplyScalar(arcHeight);

      const curve = new THREE.QuadraticBezierCurve3(start, mid, end);
      const points = curve.getPoints(56);
      const lineGeo = new THREE.BufferGeometry().setFromPoints(points);
      const lineMat = new THREE.LineBasicMaterial({
        color: 0xc6bcff,
        transparent: true,
        opacity: 0.42,
        blending: THREE.AdditiveBlending,
        depthWrite: false
      });
      globeGroup.add(new THREE.Line(lineGeo, lineMat));

      createMicroGlowCity(r.from[0], r.from[1]);
      createMicroGlowCity(r.to[0], r.to[1]);

      // 1 small glowing light comet gliding smoothly along each arc
      const cometGroup = new THREE.Group();
      const cometCore = new THREE.Mesh(
        new THREE.SphereGeometry(0.008, 10, 10),
        new THREE.MeshBasicMaterial({
          color: 0xfaf6f0,
          transparent: true,
          opacity: 0.95
        })
      );
      const cometSpriteMat = new THREE.SpriteMaterial({
        map: cometGlowTex,
        color: 0xc6bcff,
        transparent: true,
        opacity: 0.85,
        blending: THREE.AdditiveBlending,
        depthWrite: false
      });
      const cometSprite = new THREE.Sprite(cometSpriteMat);
      cometSprite.scale.set(0.052, 0.052, 1);

      cometGroup.add(cometCore);
      cometGroup.add(cometSprite);
      globeGroup.add(cometGroup);

      animatedComets.push({
        group: cometGroup,
        coreMat: cometCore.material,
        spriteMat: cometSpriteMat,
        curve,
        t: idx / routes.length,
        speed: 0.14 + (idx % 3) * 0.025
      });
    });

    // Initial rotation facing Southeast Asia / Indonesia (~112° E, -4° S)
    globeGroup.rotation.y = -((112 + 90) * Math.PI) / 180;
    globeGroup.rotation.x = 0.16;

    // Scroll-linked smooth damping scale safely clamped between 0.88 and 1.02
    const clampScale = (val) => Math.max(0.88, Math.min(1.02, val));
    let currentScale = clampScale(prefersReducedMotion ? 1.02 : 0.88);
    let targetScale = currentScale;
    globeGroup.scale.setScalar(currentScale);

    function updateScrollTargetScale() {
      if (prefersReducedMotion) {
        targetScale = 1.02;
        return;
      }
      const rect = container.getBoundingClientRect();
      const vh = window.innerHeight || document.documentElement.clientHeight;
      const boxCenter = rect.top + rect.height * 0.5;
      const startY = vh * 1.12;
      const endY = vh * 0.5;
      const raw = (startY - boxCenter) / (startY - endY);
      const progress = Math.max(0, Math.min(1, raw));
      const eased = progress * progress * (3 - 2 * progress);
      targetScale = clampScale(0.88 + (1.02 - 0.88) * eased);
    }

    updateScrollTargetScale();

    // Pointer Drag / Swipe 360° with smooth damping (NO scroll wheel zoom)
    let isDragging = false;
    let prevX = 0;
    let prevY = 0;
    let velX = 0;
    let velY = 0;

    container.addEventListener('pointerdown', (e) => {
      isDragging = true;
      velX = 0;
      velY = 0;
      prevX = e.clientX;
      prevY = e.clientY;
      container.setPointerCapture(e.pointerId);
    });

    container.addEventListener('pointermove', (e) => {
      if (!isDragging) return;
      const dx = e.clientX - prevX;
      const dy = e.clientY - prevY;
      prevX = e.clientX;
      prevY = e.clientY;

      velY = dx * 0.0055;
      velX = dy * 0.0045;
      globeGroup.rotation.y += velY;
      globeGroup.rotation.x = Math.max(-1.1, Math.min(1.1, globeGroup.rotation.x + velX));
    });

    const endDrag = () => {
      isDragging = false;
    };
    container.addEventListener('pointerup', endDrag);
    container.addEventListener('pointercancel', endDrag);

    // Resize handler
    window.addEventListener('resize', () => {
      const w = Math.max(container.clientWidth, window.innerWidth);
      const h = Math.max(container.clientHeight, window.innerHeight);
      updateCameraFraming(w, h);
      renderer.setSize(w, h, false);
    });

    // 60fps Animation Loop (smooth scroll-scale lerp + drag inertia + comets + micro-glow; NO auto-rotate)
    let lastTime = performance.now();
    function animate(now) {
      const dt = Math.min(0.05, (now - lastTime) / 1000);
      lastTime = now;

      updateScrollTargetScale();
      const lerpAlpha = 1 - Math.exp(-6.5 * dt);
      currentScale = clampScale(currentScale + (targetScale - currentScale) * lerpAlpha);
      globeGroup.scale.setScalar(currentScale);

      if (!isDragging) {
        globeGroup.rotation.y += velY;
        globeGroup.rotation.x = Math.max(-1.1, Math.min(1.1, globeGroup.rotation.x + velX));
        velX *= 0.93;
        velY *= 0.93;
        if (Math.abs(velX) < 0.00001) velX = 0;
        if (Math.abs(velY) < 0.00001) velY = 0;
      }

      animatedComets.forEach((c) => {
        c.t = (c.t + c.speed * dt) % 1;
        const pos = c.curve.getPointAt(c.t);
        c.group.position.copy(pos).multiplyScalar(1.005);
        const fade = Math.sin(c.t * Math.PI);
        c.coreMat.opacity = 0.25 + 0.75 * fade;
        c.spriteMat.opacity = 0.18 + 0.72 * fade;
      });

      pulseHalos.forEach((halo) => {
        halo.phase += dt * 1.45;
        const wave = (Math.sin(halo.phase) + 1) * 0.5;
        const s = 0.85 + wave * 0.42;
        halo.mesh.scale.set(s, s, 1);
        halo.mesh.material.opacity = 0.24 + (1 - wave) * 0.34;
      });

      renderer.render(scene, camera);
      window.requestAnimationFrame(animate);
    }

    window.requestAnimationFrame(animate);
  }

  /* ------------------------------------------------------------------------
     Reviews GPU Translate3d + Inertia Manual Infinite Scroll (60fps)
     ------------------------------------------------------------------------ */
  function initReviewsDragScroll() {
    const stage = document.getElementById('reviewsStage') || document.querySelector('.reviews-stage');
    const track = document.getElementById('reviewsTrack');
    if (!stage || !track) return;

    const originalItems = Array.from(track.children);
    const originalCount = originalItems.length;
    if (originalCount === 0) return;

    // 1. Duplikasi 3 set identik berurutan: [Set Kloning Kiri, Set Utama Tengah, Set Kloning Kanan]
    const leftFragment = document.createDocumentFragment();
    const rightFragment = document.createDocumentFragment();

    originalItems.forEach((item) => {
      const leftClone = item.cloneNode(true);
      leftClone.setAttribute('aria-hidden', 'true');
      leftFragment.appendChild(leftClone);

      const rightClone = item.cloneNode(true);
      rightClone.setAttribute('aria-hidden', 'true');
      rightFragment.appendChild(rightClone);
    });

    track.insertBefore(leftFragment, track.firstChild);
    track.appendChild(rightFragment);

    const firstSetStart = track.children[0];
    const secondSetStart = track.children[originalCount];

    let singleSetWidth = 0;
    let x = 0;
    let velocity = 0; // px per 16.6667ms frame
    let isDragging = false;
    let dragMode = null; // 'mouse' | 'touch'
    let lastClientX = 0;
    let lastMoveTime = 0;
    let touchStartX = 0;
    let touchStartY = 0;
    let touchLocked = null; // 'h' | 'v' | null
    let rafId = null;
    let lastFrameTime = 0;
    let initialized = false;

    const DAMPING = 0.935;
    const FRAME_MS = 1000 / 60;

    const wrapX = (val) => {
      if (singleSetWidth <= 0) return val;
      const offset = ((val % singleSetWidth) + singleSetWidth) % singleSetWidth;
      return offset - singleSetWidth * 2;
    };

    const applyTransform = () => {
      track.style.transform = `translate3d(${x.toFixed(2)}px, 0, 0)`;
    };

    const tick = (now) => {
      rafId = null;
      if (!lastFrameTime) lastFrameTime = now;
      const dt = Math.min(48, Math.max(1, now - lastFrameTime));
      lastFrameTime = now;

      if (!isDragging && Math.abs(velocity) > 0.05) {
        const frameScale = dt / FRAME_MS;
        x = wrapX(x + velocity * frameScale);
        velocity *= Math.pow(DAMPING, frameScale);
        if (Math.abs(velocity) <= 0.05) {
          velocity = 0;
        }
      }

      applyTransform();

      if (isDragging || Math.abs(velocity) > 0.05) {
        rafId = window.requestAnimationFrame(tick);
      } else {
        lastFrameTime = 0;
      }
    };

    const scheduleRender = () => {
      if (rafId === null) {
        rafId = window.requestAnimationFrame(tick);
      }
    };

    const measureAndSync = () => {
      if (!firstSetStart || !secondSetStart) return;
      const nextWidth = secondSetStart.offsetLeft - firstSetStart.offsetLeft;
      if (nextWidth <= 0) return;

      if (!initialized) {
        singleSetWidth = nextWidth;
        x = -singleSetWidth;
        initialized = true;
      } else if (singleSetWidth > 0 && singleSetWidth !== nextWidth) {
        x = wrapX((x / singleSetWidth) * nextWidth);
        singleSetWidth = nextWidth;
      }
      applyTransform();
    };

    measureAndSync();
    window.requestAnimationFrame(measureAndSync);
    window.addEventListener('load', measureAndSync, { once: true });
    window.addEventListener('resize', measureAndSync);

    const recordDragDelta = (clientX) => {
      const now = performance.now();
      const dx = clientX - lastClientX;
      const dt = Math.max(4, now - lastMoveTime);
      lastClientX = clientX;
      lastMoveTime = now;

      x = wrapX(x + dx);
      const instantV = (dx / dt) * FRAME_MS;
      velocity = velocity * 0.35 + instantV * 0.65;
      scheduleRender();
    };

    const endDrag = () => {
      if (!isDragging) return;
      isDragging = false;
      dragMode = null;
      touchLocked = null;
      stage.classList.remove('is-dragging');

      // Jika user menahan diam sebelum melepas, jangan lempar momentum
      if (performance.now() - lastMoveTime > 85) {
        velocity = 0;
      }
      if (Math.abs(velocity) > 0.05) {
        lastFrameTime = 0;
        scheduleRender();
      }
    };

    // Mouse click-and-drag
    stage.addEventListener('mousedown', (e) => {
      if (e.button !== 0) return;
      isDragging = true;
      dragMode = 'mouse';
      velocity = 0;
      lastClientX = e.clientX;
      lastMoveTime = performance.now();
      stage.classList.add('is-dragging');
      scheduleRender();
    });

    window.addEventListener('mousemove', (e) => {
      if (!isDragging || dragMode !== 'mouse') return;
      e.preventDefault();
      recordDragDelta(e.clientX);
    });

    window.addEventListener('mouseup', () => {
      if (dragMode === 'mouse') endDrag();
    });

    window.addEventListener('blur', endDrag);

    // Touch swipe dengan direction lock agar scroll vertikal halaman tetap natural
    stage.addEventListener('touchstart', (e) => {
      if (e.touches.length !== 1) return;
      const t = e.touches[0];
      isDragging = true;
      dragMode = 'touch';
      touchLocked = null;
      velocity = 0;
      touchStartX = t.clientX;
      touchStartY = t.clientY;
      lastClientX = t.clientX;
      lastMoveTime = performance.now();
      stage.classList.add('is-dragging');
    }, { passive: true });

    stage.addEventListener('touchmove', (e) => {
      if (!isDragging || dragMode !== 'touch' || e.touches.length !== 1) return;
      const t = e.touches[0];

      if (touchLocked === null) {
        const dx = Math.abs(t.clientX - touchStartX);
        const dy = Math.abs(t.clientY - touchStartY);
        if (dx < 5 && dy < 5) return;
        touchLocked = dx >= dy ? 'h' : 'v';
      }

      if (touchLocked === 'v') {
        isDragging = false;
        dragMode = null;
        velocity = 0;
        stage.classList.remove('is-dragging');
        return;
      }

      e.preventDefault();
      recordDragDelta(t.clientX);
    }, { passive: false });

    stage.addEventListener('touchend', () => {
      if (dragMode === 'touch') endDrag();
    }, { passive: true });

    stage.addEventListener('touchcancel', () => {
      if (dragMode === 'touch') endDrag();
    }, { passive: true });

    // Horizontal trackpad / mouse wheel (Shift + wheel) responsif tanpa lag
    stage.addEventListener('wheel', (e) => {
      const absX = Math.abs(e.deltaX);
      const absY = Math.abs(e.deltaY);
      const isHorizontalIntent = absX > absY || (e.shiftKey && absY > 0);
      if (!isHorizontalIntent) return;

      e.preventDefault();
      let delta = absX >= absY ? e.deltaX : e.deltaY;
      if (e.deltaMode === 1) delta *= 32;
      else if (e.deltaMode === 2) delta *= 400;

      velocity = 0;
      x = wrapX(x - delta);
      scheduleRender();
    }, { passive: false });
  }

  /* ------------------------------------------------------------------------
     Footer Real Version-4 (33x33) QR Code SVG Generator
     ------------------------------------------------------------------------ */
  function initFooterQR() {
    const container = document.getElementById('footerQrBox');
    if (!container) return;

    const text = 'https://rideon.id/unduh-apk';
    const SIZE = 33; // Version 4

    // GF(256) tables (primitive poly 0x11d)
    const EXP = new Uint8Array(512);
    const LOG = new Uint8Array(256);
    let x = 1;
    for (let i = 0; i < 255; i++) {
      EXP[i] = x;
      LOG[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11d;
    }
    for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];

    const gfMul = (a, b) => (a === 0 || b === 0 ? 0 : EXP[LOG[a] + LOG[b]]);

    function rsGenerator(deg) {
      let poly = [1];
      for (let i = 0; i < deg; i++) {
        const next = new Array(poly.length + 1).fill(0);
        const factor = EXP[i];
        for (let j = 0; j < poly.length; j++) {
          next[j] ^= poly[j];
          next[j + 1] ^= gfMul(poly[j], factor);
        }
        poly = next;
      }
      return poly;
    }

    function rsEncode(data, ecLen) {
      const gen = rsGenerator(ecLen);
      const res = new Uint8Array(data.length + ecLen);
      res.set(data);
      for (let i = 0; i < data.length; i++) {
        const coef = res[i];
        if (coef !== 0) {
          for (let j = 0; j < gen.length; j++) {
            res[i + j] ^= gfMul(gen[j], coef);
          }
        }
      }
      return res.slice(data.length);
    }

    // Encode Byte mode for Version 4-M (64 data codewords, 2 blocks of 32 + 18 EC)
    const bytes = new TextEncoder().encode(text);
    const bits = [];
    const pushBits = (val, len) => {
      for (let i = len - 1; i >= 0; i--) bits.push((val >>> i) & 1);
    };
    pushBits(0b0100, 4); // Byte mode
    pushBits(bytes.length, 8); // Char count (V4)
    for (const b of bytes) pushBits(b, 8);
    const totalDataBits = 64 * 8;
    const termLen = Math.min(4, totalDataBits - bits.length);
    pushBits(0, termLen);
    while (bits.length % 8 !== 0) bits.push(0);
    const dataBytes = [];
    for (let i = 0; i < bits.length; i += 8) {
      let v = 0;
      for (let j = 0; j < 8; j++) v = (v << 1) | bits[i + j];
      dataBytes.push(v);
    }
    const pads = [0xec, 0x11];
    let padIdx = 0;
    while (dataBytes.length < 64) {
      dataBytes.push(pads[padIdx % 2]);
      padIdx++;
    }

    const b1 = new Uint8Array(dataBytes.slice(0, 32));
    const b2 = new Uint8Array(dataBytes.slice(32, 64));
    const ec1 = rsEncode(b1, 18);
    const ec2 = rsEncode(b2, 18);

    const stream = [];
    for (let i = 0; i < 32; i++) {
      stream.push(b1[i], b2[i]);
    }
    for (let i = 0; i < 18; i++) {
      stream.push(ec1[i], ec2[i]);
    }
    const streamBits = [];
    for (const cw of stream) {
      for (let i = 7; i >= 0; i--) streamBits.push((cw >>> i) & 1);
    }
    for (let i = 0; i < 7; i++) streamBits.push(0); // V4 remainder bits

    // Build matrix
    const mat = Array.from({ length: SIZE }, () => new Int8Array(SIZE).fill(-1));
    const isFunc = Array.from({ length: SIZE }, () => new Uint8Array(SIZE));

    const setFunc = (r, c, val) => {
      if (r >= 0 && r < SIZE && c >= 0 && c < SIZE) {
        mat[r][c] = val;
        isFunc[r][c] = 1;
      }
    };

    const drawFinder = (r0, c0) => {
      for (let dr = -1; dr <= 7; dr++) {
        for (let dc = -1; dc <= 7; dc++) {
          const r = r0 + dr;
          const c = c0 + dc;
          if (r < 0 || r >= SIZE || c < 0 || c >= SIZE) continue;
          const inBox = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
          const onOuter = dr === 0 || dr === 6 || dc === 0 || dc === 6;
          const onInner = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
          setFunc(r, c, inBox && (onOuter || onInner) ? 1 : 0);
        }
      }
    };

    drawFinder(0, 0);
    drawFinder(0, SIZE - 7);
    drawFinder(SIZE - 7, 0);

    // Alignment pattern at (26, 26) for Version 4
    for (let dr = -2; dr <= 2; dr++) {
      for (let dc = -2; dc <= 2; dc++) {
        const val = Math.abs(dr) === 2 || Math.abs(dc) === 2 || (dr === 0 && dc === 0) ? 1 : 0;
        setFunc(26 + dr, 26 + dc, val);
      }
    }

    // Timing patterns
    for (let i = 8; i < SIZE - 8; i++) {
      const v = i % 2 === 0 ? 1 : 0;
      if (!isFunc[6][i]) setFunc(6, i, v);
      if (!isFunc[i][6]) setFunc(i, 6, v);
    }

    // Reserve format info + dark module
    for (let i = 0; i < 9; i++) {
      if (i !== 6) {
        isFunc[8][i] = 1;
        isFunc[i][8] = 1;
      }
    }
    for (let i = SIZE - 8; i < SIZE; i++) {
      isFunc[8][i] = 1;
      isFunc[i][8] = 1;
    }
    setFunc(SIZE - 8, 8, 1);

    // Place data bits in zig-zag
    let bitIdx = 0;
    let upward = true;
    for (let col = SIZE - 1; col >= 1; col -= 2) {
      if (col === 6) col--;
      for (let step = 0; step < SIZE; step++) {
        const row = upward ? SIZE - 1 - step : step;
        for (let dc = 0; dc < 2; dc++) {
          const c = col - dc;
          if (!isFunc[row][c]) {
            mat[row][c] = bitIdx < streamBits.length ? streamBits[bitIdx++] : 0;
          }
        }
      }
      upward = !upward;
    }

    const maskFn = (m, r, c) => {
      switch (m) {
        case 0: return (r + c) % 2 === 0;
        case 1: return r % 2 === 0;
        case 2: return c % 3 === 0;
        case 3: return (r + c) % 3 === 0;
        case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
        case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
        case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
        case 7: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
        default: return false;
      }
    };

    const writeFormat = (grid, mask) => {
      const data = (0b00 << 3) | mask; // ECC M = 00
      let rem = data << 10;
      const poly = 0x537;
      for (let i = 14; i >= 10; i--) {
        if ((rem >>> i) & 1) rem ^= poly << (i - 10);
      }
      const fmt = ((data << 10) | rem) ^ 0x5412;
      for (let i = 0; i < 6; i++) grid[8][i] = (fmt >>> (14 - i)) & 1;
      grid[8][7] = (fmt >>> 8) & 1;
      grid[8][8] = (fmt >>> 7) & 1;
      grid[7][8] = (fmt >>> 6) & 1;
      for (let i = 0; i < 6; i++) grid[5 - i][8] = (fmt >>> (5 - i)) & 1;
      for (let i = 0; i < 8; i++) grid[8][SIZE - 1 - i] = (fmt >>> i) & 1;
      for (let i = 0; i < 7; i++) grid[SIZE - 1 - i][8] = (fmt >>> (14 - i)) & 1;
    };

    const evalPenalty = (grid) => {
      let score = 0;
      for (let r = 0; r < SIZE; r++) {
        let run = 1;
        for (let c = 1; c < SIZE; c++) {
          if (grid[r][c] === grid[r][c - 1]) {
            run++;
            if (run === 5) score += 3;
            else if (run > 5) score += 1;
          } else run = 1;
        }
      }
      for (let c = 0; c < SIZE; c++) {
        let run = 1;
        for (let r = 1; r < SIZE; r++) {
          if (grid[r][c] === grid[r - 1][c]) {
            run++;
            if (run === 5) score += 3;
            else if (run > 5) score += 1;
          } else run = 1;
        }
      }
      for (let r = 0; r < SIZE - 1; r++) {
        for (let c = 0; c < SIZE - 1; c++) {
          const s = grid[r][c] + grid[r + 1][c] + grid[r][c + 1] + grid[r + 1][c + 1];
          if (s === 0 || s === 4) score += 3;
        }
      }
      return score;
    };

    let bestGrid = null;
    let bestScore = Infinity;
    for (let m = 0; m < 8; m++) {
      const g = mat.map((row, r) =>
        row.map((val, c) => (isFunc[r][c] ? val : val ^ (maskFn(m, r, c) ? 1 : 0)))
      );
      writeFormat(g, m);
      const s = evalPenalty(g);
      if (s < bestScore) {
        bestScore = s;
        bestGrid = g;
      }
    }

    let pathD = '';
    for (let r = 0; r < SIZE; r++) {
      for (let c = 0; c < SIZE; c++) {
        if (bestGrid[r][c] === 1) {
          pathD += `M${c},${r}h1v1h-1z`;
        }
      }
    }

    container.innerHTML = `<svg viewBox="-1.5 -1.5 ${SIZE + 3} ${SIZE + 3}" width="126" height="126" shape-rendering="crispEdges" role="img" aria-label="QR Code Unduh RideOn"><rect x="-1.5" y="-1.5" width="${SIZE + 3}" height="${SIZE + 3}" fill="#FFFFFF"/><path d="${pathD}" fill="#111111"/></svg>`;
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => {
      initGlobe();
      initReviewsDragScroll();
      initFooterQR();
    });
  } else {
    initGlobe();
    initReviewsDragScroll();
    initFooterQR();
  }
})();
