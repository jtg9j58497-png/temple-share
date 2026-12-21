function setupTemplePhoneAlerts(db, currentUser) {
  const controls = document.getElementById('phone-alerts');
  const status = document.getElementById('phone-alert-status');
  const save = document.getElementById('phone-alert-save');
  const stop = document.getElementById('phone-alert-stop');
  const options = [...controls.querySelectorAll('input')];
  const serviceWorkers = window.isSecureContext ? navigator.serviceWorker : null;
  const appleMobile = /iPhone|iPad|iPod/.test(navigator.userAgent) ||
    (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
  const openedFromHomeScreen = navigator.standalone || matchMedia('(display-mode: standalone)').matches;
  const needsHomeScreen = appleMobile && !openedFromHomeScreen;
  const registrationUrl = new URL('./phone-alert-worker.js', location.href);
  let state, revision = 0, retry = false;

  if (serviceWorkers && !needsHomeScreen) {
    serviceWorkers.register(registrationUrl).catch(() => {});
  }

  async function withSetupTimeout(promise) {
    let timer;
    try {
      return await Promise.race([promise, new Promise((_, reject) => {
        timer = setTimeout(() => reject(Error('Notification setup timed out')), 12000);
      })]);
    } finally {
      clearTimeout(timer);
    }
  }

  async function prepareSettings() {
    const registration = await serviceWorkers.register(registrationUrl);
    const worker = registration.active ? registration : await serviceWorkers.ready;
    const manager = worker.pushManager;
    if (!manager) return null;
    const subscription = await manager.getSubscription();
    const result = requireData(await db.rpc('get_temple_phone_alert_settings', {
      p_endpoint: subscription?.endpoint ?? null,
    }));
    if (!result.public_key) throw Error('Phone alert key unavailable');
    return {manager, subscription, result};
  }

  function requireData(result) {
    if (result.error) throw result.error;
    return result.data;
  }

  function keyBytes(key) {
    return Uint8Array.from(atob(key.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4-key.length%4)%4)),
      character => character.charCodeAt(0));
  }

  async function load() {
    const version = ++revision;
    const uid = currentUser();
    state = null;
    retry = false;
    save.disabled = true;
    save.textContent = 'Enable Phone Alerts';
    stop.hidden = true;
    for (const option of options) option.checked = option.defaultChecked;
    status.textContent = '';
    if (!uid) return;
    if (needsHomeScreen) {
      TempleFeedback.show(status, 'To enable alerts on iPhone or iPad, open Temple Name Share from its Home Screen icon with Open as Web App turned on.', 'warning', {scroll:false});
      return;
    }
    if (!serviceWorkers) {
      TempleFeedback.show(status, 'Phone alerts are unavailable in this browser.', 'warning', {scroll:false});
      return;
    }
    status.textContent = 'Checking phone alerts…';
    try {
      const setup = await withSetupTimeout(prepareSettings());
      if (version !== revision || uid !== currentUser()) return;
      if (!setup) {
        TempleFeedback.show(status, 'This browser does not support phone alerts. If you’re using an iPhone or iPad, update iOS or iPadOS and open the app from its Home Screen icon.', 'warning', {scroll:false});
        return;
      }
      const {manager, subscription, result} = setup;
      if (result.events) {
        for (const option of options) option.checked = result.events.includes(option.value);
      }
      state = {manager, subscription, key: keyBytes(result.public_key), uid};
      stop.hidden = !result.events;
      save.textContent = result.events ? 'Save Alert Preferences' : 'Enable Phone Alerts';
      save.disabled = false;
      status.textContent = result.events ? 'Phone alerts are enabled on this device.' : '';
    } catch {
      if (version !== revision || uid !== currentUser()) return;
      retry = true;
      save.textContent = 'Retry Phone Alert Setup';
      save.disabled = false;
      TempleFeedback.show(status, 'Phone alert setup could not connect. Tap Retry Phone Alert Setup to try again.', 'warning', {scroll:false});
    }
  }

  save.onclick = async () => {
    if (retry) {
      await load();
      return;
    }
    const selected = options.filter(option => option.checked).map(option => option.value);
    const current = state;
    if (!current || current.uid !== currentUser()) return;
    if (!selected.length) {
      TempleFeedback.show(status, 'Choose at least one type of alert or turn phone alerts off.', 'warning');
      return;
    }
    save.disabled = stop.disabled = true;
    try {
      // Call subscribe directly from the button gesture on iPhone and iPad.
      const subscription = current.subscription || await current.manager.subscribe({
        userVisibleOnly: true, applicationServerKey: current.key,
      });
      if (current.uid !== currentUser()) {
        await subscription.unsubscribe();
        return;
      }
      requireData(await db.rpc('save_temple_phone_alerts', {
        p_subscription: subscription.toJSON(), p_events: selected,
      }));
      await load();
      if (current.uid === currentUser()) {
        if (state) TempleFeedback.show(status, 'Phone alert preferences saved successfully.', 'success');
        else TempleFeedback.show(status, 'Preferences were saved, but the current device status could not be verified. Retry setup.', 'warning');
      }
    } catch {
      if (current.uid === currentUser()) TempleFeedback.show(status, globalThis.Notification?.permission === 'denied'
        ? 'Notifications are blocked on this device. Allow them in your browser or device settings.'
        : 'Phone alerts could not be saved. Try again.', 'error');
    } finally {
      save.disabled = !state && !retry;
      stop.disabled = false;
    }
  };

  async function disable() {
    if (!serviceWorkers) return;
    const worker = await withSetupTimeout(serviceWorkers.getRegistration(registrationUrl));
    const subscription = await withSetupTimeout(worker?.pushManager?.getSubscription());
    if (!subscription) return;
    const removed = await subscription.unsubscribe().catch(() => false);
    try {
      requireData(await db.rpc('remove_temple_phone_alerts', {p_endpoint: subscription.endpoint}));
    } catch (error) {
      if (!removed) throw error;
    }
  }

  stop.onclick = async () => {
    const uid = currentUser();
    save.disabled = stop.disabled = true;
    try {
      await disable();
      await load();
      if (uid === currentUser() && state) TempleFeedback.show(status, 'Phone alerts are off on this device.', 'success');
    } catch {
      if (uid === currentUser()) TempleFeedback.show(status, 'Phone alerts could not be turned off. Try again.', 'error');
    } finally {
      save.disabled = !state && !retry;
      stop.disabled = false;
    }
  };

  return {load, disable};
}
