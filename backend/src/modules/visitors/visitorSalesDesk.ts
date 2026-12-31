/** Sales-desk defaults for HRMS visitor check-in. */

export function defaultDeskSalesManagerId(opts: {
  assignedToId?: number | null;
  telecallerId?: number | null;
}): number | null {
  const assigned = Number(opts.assignedToId);
  if (Number.isFinite(assigned) && assigned > 0) return assigned;
  const telecaller = Number(opts.telecallerId);
  if (Number.isFinite(telecaller) && telecaller > 0) return telecaller;
  return null;
}

export function managerChangeRequiresReason(opts: {
  selectedAssignedToId?: number | null;
  currentAssignedToId?: number | null;
  telecallerId?: number | null;
}): boolean {
  const selected = Number(opts.selectedAssignedToId);
  if (!Number.isFinite(selected) || selected <= 0) return false;
  const current = Number(opts.currentAssignedToId);
  if (Number.isFinite(current) && current > 0) return selected !== current;
  const telecaller = Number(opts.telecallerId);
  if (Number.isFinite(telecaller) && telecaller > 0) return selected !== telecaller;
  return false;
}

export function shouldSyncSalesLeadOnCheckIn(opts: {
  isSiteVisit?: boolean;
  crmLeadId?: string | null;
  visitorType?: string | null;
}): boolean {
  if (opts.isSiteVisit) return true;
  if (opts.crmLeadId && String(opts.crmLeadId).trim()) return true;
  return false;
}
