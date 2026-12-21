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

  button.onclick = async () => {
    if (button.disabled || !email.reportValidity()) return;

    const restoreFocus = document.activeElement === button;
    button.disabled = true;
    reportStatus('Requesting a password reset email…');
    try {
      const result = await auth.resetPasswordForEmail(email.value.trim(), { redirectTo });
      if (result.error) {
        if (result.error.status === 429) {
          reportStatus('Too many reset requests. Wait a moment before trying again.');
          return;
        }
        throw result.error;
      }
      reportStatus('If an account exists for that address, check your inbox for a password reset link.');
    } catch {
      reportStatus('Could not request a password reset email. Try again.');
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
