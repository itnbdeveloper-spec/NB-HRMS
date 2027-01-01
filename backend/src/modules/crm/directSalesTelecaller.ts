/** When a salesperson is assigned and no telecaller exists, use the same person as telecaller. */
export function telecallerIdForDirectSalesAssign(
  currentTelecallerId?: number | null,
  assignedToId?: number | null,
): number | null {
  if (currentTelecallerId && currentTelecallerId > 0) return currentTelecallerId;
  if (assignedToId && assignedToId > 0) return assignedToId;
  return currentTelecallerId ?? null;
}
