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
  let state, revision = 0, retry = false, pending = null, loading = null, signingOut = false;
  stop.textContent = 'Disable Phone Alerts';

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

  async function prepareSettings(valid) {
    const registration = await serviceWorkers.register(registrationUrl);
    if (!valid()) return null;
    const worker = registration.active ? registration : await serviceWorkers.ready;
    if (!valid()) return null;
    const manager = worker.pushManager;
    if (!manager) return null;
    const subscription = await manager.getSubscription();
    if (!valid()) return null;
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

  const notify = (message, kind = 'info') =>
    TempleFeedback.show(status, message, kind, {scroll:false, compact:kind === 'success'});
  const selectedEvents = () => options.filter(option => option.checked).map(option => option.value);
  const showEvents = events => {
    for (const option of options) option.checked = events.includes(option.value);
  };
  function lock(locked) {
    for (const option of options) option.disabled = locked || !state;
    save.disabled = locked || (!state && !retry);
    stop.disabled = locked;
  }
  function render() {
    const enabled = !!state?.enabled;
    save.hidden = enabled;
    stop.hidden = !enabled;
    const checking = loading?.uid === currentUser() && !!loading;
    save.textContent = checking ? 'Checking Phone Alerts…' : retry ? 'Retry Phone Alert Setup' : 'Enable Phone Alerts';
    lock(!!pending || signingOut || checking);
  }
  function load() {
    const uid = currentUser();
    if (signingOut) return Promise.resolve();
    if (loading?.uid === uid && loading) return loading.promise;
    const record = {uid, promise: null};
    loading = record;
    record.promise = loadSettings(uid, record).finally(() => {
      if (loading !== record) return;
      loading = null;
      if (uid === currentUser() && !signingOut) render();
    });
    return record.promise;
  }
  function ensureLoaded() {
    if (!currentUser() || signingOut) return Promise.resolve();
    if (state?.uid === currentUser() && !retry) return Promise.resolve();
    return load();
  }
  async function loadSettings(uid, record) {
    if (pending) await pending;
    if (signingOut || uid !== currentUser() || loading !== record) return;
    const version = ++revision;
    state = null;
    retry = false;
    for (const option of options) option.checked = option.defaultChecked;
    render();
    notify('');
    if (!uid) return;
    if (needsHomeScreen) {
      notify('Open Temple Name SHARE from your Home Screen to enable phone alerts.', 'warning');
      return;
    }
    if (!serviceWorkers) {
      notify('Phone alerts are unavailable in this browser.', 'warning');
      return;
    }
    notify('Checking phone alerts…');
    let setupOpen = true;
    const valid = () => setupOpen && !signingOut && version === revision && uid === currentUser() && loading === record;
    try {
      const setup = await withSetupTimeout(prepareSettings(valid));
      if (!valid()) return;
      if (!setup) {
        notify('This browser does not support phone alerts. If you’re using an iPhone or iPad, update iOS or iPadOS and open the app from its Home Screen icon.', 'warning');
        return;
      }
      const {manager, subscription, result} = setup;
      const enabled = !!subscription && Array.isArray(result.events) && result.events.length > 0;
      if (enabled) showEvents(result.events);
      state = {manager, subscription, key: keyBytes(result.public_key), uid, enabled,
        saved: enabled ? [...result.events] : []};
      render();
      notify(enabled ? 'Phone alerts are enabled on this device.' : '', enabled ? 'success' : 'info');
    } catch {
      if (!valid()) return;
      retry = true;
      render();
      notify('Phone alert setup could not connect. Tap Retry Phone Alert Setup to try again.', 'warning');
    } finally { setupOpen = false; }
  }

  // Serialize changes, including sign-out, so an earlier save cannot overwrite a later disable.
  async function change(work) {
    if (pending || signingOut || !state || state.uid !== currentUser()) return;
    const current = state, version = revision;
    const valid = () => !signingOut && version === revision && current.uid === currentUser();
    lock(true);
    const task = work(current, valid);
    pending = task;
    try {
      await task;
    } finally {
      if (pending === task) pending = null;
      if (valid()) render();
    }
  }
  function saved(current, subscription, events) {
    current.subscription = subscription;
    current.enabled = true;
    current.saved = [...events];
    notify('Preferences Saved', 'success');
  }
  save.onclick = async () => {
    if (pending || signingOut) return;
    if (retry) { await load(); return; }
    if (!state || state.enabled) return;
    const events = selectedEvents();
    if (!events.length) {
      notify('Choose at least one type of alert.', 'warning');
      return;
    }
    await change(async (current, valid) => {
      let subscription = current.subscription;
      const wasSubscribed = !!subscription;
      notify('Enabling phone alerts…');
      try {
        // Subscribe directly from the initial button gesture (required on iPhone and iPad).
        subscription = subscription || await current.manager.subscribe({
          userVisibleOnly: true, applicationServerKey: current.key,
        });
        if (!valid()) {
          if (!wasSubscribed) await subscription.unsubscribe().catch(() => false);
          return;
        }
        current.subscription = subscription;
        requireData(await db.rpc('save_temple_phone_alerts', {
          p_subscription: subscription.toJSON(), p_events: events,
        }));
        if (valid()) saved(current, subscription, events);
      } catch {
        if (valid()) notify(globalThis.Notification?.permission === 'denied'
          ? 'Notifications are blocked on this device. Allow them in your browser or device settings.'
          : 'Phone alerts could not be enabled. Try again.', 'error');
      }
    });
  };

  for (const option of options) option.addEventListener('change', async () => {
    if (!state?.enabled || state.uid !== currentUser() || pending || signingOut) return;
    const events = selectedEvents();
    if (!events.length) {
      showEvents(state.saved);
      notify('To stop all alerts, tap Disable Phone Alerts.', 'warning');
      return;
    }
    await change(async (current, valid) => {
      notify('Saving preferences…');
      try {
        requireData(await db.rpc('save_temple_phone_alerts', {
          p_subscription: current.subscription.toJSON(), p_events: events,
        }));
        if (valid()) saved(current, current.subscription, events);
      } catch {
        if (!valid()) return;
        // Reconcile with the server in case the save succeeded but its response was interrupted.
        try {
          const result = requireData(await db.rpc('get_temple_phone_alert_settings', {
            p_endpoint: current.subscription.endpoint,
          }));
          if (!valid()) return;
          if (Array.isArray(result.events) && result.events.length) {
            current.saved = [...result.events];
            showEvents(current.saved);
            if (events.length === current.saved.length && events.every(event => current.saved.includes(event))) {
              notify('Preferences Saved', 'success');
              return;
            }
          } else {
            current.enabled = false;
            current.saved = [];
          }
        } catch { /* Keep the last confirmed preferences. */ }
        if (valid()) {
          if (current.enabled) showEvents(current.saved);
          notify('Could not save preferences. Check your connection and try again.', 'error');
        }
      }
    });
  });

  async function removeSubscription(uid) {
    if (!serviceWorkers || !uid || uid !== currentUser()) return null;
    const worker = await withSetupTimeout(serviceWorkers.getRegistration(registrationUrl));
    if (uid !== currentUser()) return null;
    const subscription = await withSetupTimeout(worker?.pushManager?.getSubscription());
    if (!subscription || uid !== currentUser()) return null;
    const removed = await subscription.unsubscribe().catch(() => false);
    if (uid !== currentUser()) return null;
    try {
      requireData(await db.rpc('remove_temple_phone_alerts', {p_endpoint: subscription.endpoint}));
    } catch (error) {
      if (!removed) throw error;
    }
    return removed ? null : subscription;
  }

  // Called before account sign-out; drain pending saves before removing the device subscription.
  async function disable() {
    const uid = currentUser();
    signingOut = true;
    loading = null;
    revision++;
    state = null;
    retry = false;
    for (const option of options) option.checked = option.defaultChecked;
    render();
    notify('');
    try {
      if (pending) await pending;
      await removeSubscription(uid);
    } finally {
      signingOut = false;
    }
  }

  stop.onclick = async () => {
    if (!state?.enabled || pending || signingOut) return;
    await change(async (current, valid) => {
      notify('Disabling phone alerts…');
      try {
        const subscription = await removeSubscription(current.uid);
        if (!valid()) return;
        current.subscription = subscription;
        current.enabled = false;
        current.saved = [];
        notify('Phone alerts are off on this device.', 'success');
      } catch {
        if (valid()) notify('Phone alerts could not be turned off. Try again.', 'error');
      }
    });
  };

  return {load, ensureLoaded, disable};
}
