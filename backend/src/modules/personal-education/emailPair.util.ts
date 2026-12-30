export function normalizeEmail(value?: string | null): string | null {
  const trimmed = value?.trim().toLowerCase();
  return trimmed ? trimmed : null;
}

export function profileEmailError(message: string, status = 400): Error & { status: number } {
  const err = new Error(message) as Error & { status: number };
  err.status = status;
  return err;
}

/** Personal and official emails may both be present, but they must be different addresses. */
export function assertDistinctProfileEmails(
  personal?: string | null,
  institute?: string | null,
) {
  const personalEmail = normalizeEmail(personal);
  const instituteEmail = normalizeEmail(institute);
  if (personalEmail && instituteEmail && personalEmail === instituteEmail) {
    throw profileEmailError('Personal email and official email must be different');
  }
}

export function assertPersonalEmailIsGmail(personal?: string | null) {
  const personalEmail = normalizeEmail(personal);
  if (personalEmail && !personalEmail.endsWith('@gmail.com')) {
    throw profileEmailError('Personal email must be a Gmail address');
  }
}

export function assertLocalProfileEmails(
  personal?: string | null,
  institute?: string | null,
) {
  const personalEmail = normalizeEmail(personal);
  const instituteEmail = normalizeEmail(institute);
  if (!personalEmail && !instituteEmail) {
    throw profileEmailError('Provide a personal email or an institutional email');
  }
  assertPersonalEmailIsGmail(personalEmail);
  assertDistinctProfileEmails(personalEmail, instituteEmail);
}
