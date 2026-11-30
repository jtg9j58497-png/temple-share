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
  return true;
}
