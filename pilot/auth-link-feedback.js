function showAuthLinkFeedback() {
  const url = new URL(window.location.href);
  const details = [new URLSearchParams(url.hash.slice(1)), url.searchParams];
  // Leave successful callbacks for Supabase Auth to process.
  if (details.some(params => params.has('access_token') || params.has('code') || params.has('token_hash'))) {
    return false;
  }

  const failure = details.find(params => params.has('error_code') || params.has('error'));
  if (!failure) return false;

  const expired = ['otp_expired', 'flow_state_expired'].includes(failure.get('error_code'));
  const feedback = document.getElementById('auth-link-feedback');
  feedback.textContent = expired
    ? 'This email link has expired or already been used. If you were resetting your password, request a new reset email.'
    : 'This email link could not be opened. If you were resetting your password, request a new reset email.';
  feedback.hidden = false;
  TempleFeedback.show(feedback, feedback.textContent, 'error', {scroll:false});
  return true;
}

function bindPasswordReset(auth, redirectTo, reportStatus) {
  const email = document.getElementById('email');
  const button = document.getElementById('reset');

  const feedback = document.createElement('p');
  feedback.setAttribute('role', 'status');
  feedback.hidden = true;
  button.parentElement.after(feedback);
  function report(message, error = false, kind = error ? 'error' : 'info') {
    feedback.textContent = message;
    feedback.hidden = false;
    TempleFeedback.show(feedback, message, kind);
    reportStatus(message);
  }
  button.onclick = async () => {
    if (button.disabled || !email.reportValidity()) return;

    const restoreFocus = document.activeElement === button;
    button.disabled = true;
    report('Requesting a password reset email…');
    try {
      const result = await auth.resetPasswordForEmail(email.value.trim(), { redirectTo });
      if (result.error) {
        if (result.error.status === 429 || ['over_email_send_rate_limit','over_request_rate_limit'].includes(result.error.code)) {
          report('Too many reset requests. Please wait before requesting another email.', true, 'warning');
          return;
        }
        throw result.error;
      }
      report('Password reset requested. If an account exists for that address, check your inbox for a password reset link.', false, 'success');
    } catch (error) {
      const status = Number(error?.status);
      report(status >= 500 ? 'The email service could not send a reset request. Contact the pilot organizer.' : 'Could not request a password reset email. Contact the pilot organizer if this persists.', true);
    } finally {
      button.disabled = false;
      if (restoreFocus && document.activeElement === document.body) button.focus();
    }
  };
}

function createTempleShareClient(url, key, options) {
  if (typeof supabase !== 'undefined' && typeof supabase.createClient === 'function') {
    return supabase.createClient(url, key, options);
  }

  const message = 'Temple Name Share could not load the sign-in service.';
  const status = document.getElementById('status');
  status.textContent = message;
  for (const id of ['signup', 'signin', 'reset']) {
    const button = document.getElementById(id);
    if (button) button.disabled = true;
  }

  const retry = document.createElement('button');
  retry.type = 'button';
  retry.textContent = 'Reload page';
  retry.onclick = () => location.reload();
  status.after(retry);
  throw new Error(message);
}


/* Password visibility is local to the field; never copy or transmit its value. */
function installPasswordVisibility() {
  for (const field of document.querySelectorAll('input[type="password"]')) {
    if (!field.id || field.dataset.visibilityControl) continue;
    const label = field.closest('label');
    if (!label) continue;
    const toggle = document.createElement('button');
    toggle.type = 'button';
    toggle.className = 'password-visibility-toggle';
    toggle.setAttribute('aria-controls', field.id);
    toggle.style.cssText = 'display:block;background:transparent;border:0;color:#263b52;text-decoration:underline;font:inherit;font-size:.9rem;padding:6px 0;margin:0 0 10px;cursor:pointer;text-align:left;min-height:32px';
    const fieldName = label.textContent.trim();
    let visible = false;
    function setVisible(show) {
      visible = Boolean(show);
      field.type = visible ? 'text' : 'password';
      // WebKit can retain a visual mask after the input type changes.
      // Change only the presentation; never extract, clone or rewrite a credential.
      if (visible) field.style.setProperty('-webkit-text-security', 'none');
      else field.style.removeProperty('-webkit-text-security');
      toggle.textContent = visible ? 'Hide password' : 'Show password';
      toggle.setAttribute('aria-label', toggle.textContent + ' — ' + fieldName);
    }
    setVisible(false);
    field.dataset.visibilityControl = 'true';
    label.after(toggle);
    toggle.addEventListener('click', () => setVisible(!visible));
    // Safari can blur the input with a null relatedTarget when its button
    // is tapped. Mask only when focus or a pointer actually moves outside
    // this field/control pair; do not reset the state before the toggle click.
    const maskOutside = event => {
      if (event.target !== field && !toggle.contains(event.target)) setVisible(false);
    };
    document.addEventListener('focusin', maskOutside);
    document.addEventListener('pointerdown', maskOutside, true);
    // Older browsers without Pointer Events still report mouse/touch presses.
    if (typeof window.PointerEvent !== 'function') {
      document.addEventListener('mousedown', maskOutside, true);
      document.addEventListener('touchstart', maskOutside, { capture: true, passive: true });
    }
    field.addEventListener('input', () => {
      if (!field.value) setVisible(false);
    });
    if (field.form) {
      field.form.addEventListener('submit', () => setVisible(false), true);
      field.form.addEventListener('reset', () => setVisible(false));
    }
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) setVisible(false);
    });
    window.addEventListener('pagehide', () => setVisible(false));
  }
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', installPasswordVisibility, { once: true });
} else {
  installPasswordVisibility();
}
