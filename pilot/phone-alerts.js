function setupTemplePhoneAlerts(db, currentUser) {
  const controls = document.getElementById('phone-alerts');
  const status = document.getElementById('phone-alert-status');
  const save = document.getElementById('phone-alert-save');
  const stop = document.getElementById('phone-alert-stop');
  const options = [...controls.querySelectorAll('input')];
  const supported = window.isSecureContext && 'serviceWorker' in navigator &&
    'PushManager' in window && 'Notification' in window;
  const registration = 'serviceWorker' in navigator
    ? navigator.serviceWorker.register('./phone-alert-worker.js').catch(() => null)
    : Promise.resolve(null);
  let state, revision = 0;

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
    save.disabled = true;
    stop.hidden = true;
    for (const option of options) option.checked = true;
    if (!uid) return;
    if (!supported) {
      status.textContent = 'On iPhone or iPad, add Temple Name Share to the Home Screen and open it from its icon to enable alerts. On other devices, open it in a browser that supports web push.';
      return;
    }
    status.textContent = 'Checking phone alerts…';
    try {
      if (!await registration) throw Error('Registration unavailable');
      const worker = await navigator.serviceWorker.ready;
      const subscription = await worker.pushManager.getSubscription();
      const result = requireData(await db.rpc('get_temple_phone_alert_settings', {
        p_endpoint: subscription?.endpoint ?? null,
      }));
      if (version !== revision || uid !== currentUser()) return;
      if (!result.public_key) throw Error('Phone alerts unavailable');
      if (result.events) {
        for (const option of options) option.checked = result.events.includes(option.value);
      }
      state = {worker, subscription, key: keyBytes(result.public_key), uid};
      stop.hidden = !result.events;
      save.textContent = result.events ? 'Save Alert Preferences' : 'Enable Phone Alerts';
      save.disabled = false;
      status.textContent = result.events ? 'Phone alerts are enabled on this device.' : '';
    } catch {
      if (version === revision) status.textContent = 'Phone alerts could not load. Reopen Settings to try again.';
    }
  }

  save.onclick = async () => {
    const selected = options.filter(option => option.checked).map(option => option.value);
    const current = state;
    if (!current || current.uid !== currentUser()) return;
    if (!selected.length) {
      status.textContent = 'Choose at least one type of alert or turn phone alerts off.';
      return;
    }
    save.disabled = stop.disabled = true;
    try {
      // Call subscribe directly from the button gesture on iPhone and iPad.
      const subscription = current.subscription || await current.worker.pushManager.subscribe({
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
    } catch {
      status.textContent = Notification.permission === 'denied'
        ? 'Notifications are blocked on this device. Allow them in your browser or device settings.'
        : 'Phone alerts could not be saved. Try again.';
    } finally {
      save.disabled = !state;
      stop.disabled = false;
    }
  };

  async function disable() {
    const worker = await registration;
    const subscription = await worker?.pushManager?.getSubscription();
    if (!subscription) return;
    const removed = await subscription.unsubscribe().catch(() => false);
    try {
      requireData(await db.rpc('remove_temple_phone_alerts', {p_endpoint: subscription.endpoint}));
    } catch (error) {
      if (!removed) throw error;
    }
  }

  stop.onclick = async () => {
    save.disabled = stop.disabled = true;
    try {
      await disable();
      await load();
      if (state) status.textContent = 'Phone alerts are off on this device.';
    } catch {
      status.textContent = 'Phone alerts could not be turned off. Try again.';
    } finally {
      save.disabled = !state;
      stop.disabled = false;
    }
  };

  return {load, disable};
}
