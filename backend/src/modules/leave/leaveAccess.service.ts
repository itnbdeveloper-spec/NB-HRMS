import { prisma } from '../../config/prisma';
import {
  isItAdminRole,
  isSuperAdminRole,
  isSystemAdminRole,
} from '../auth/permissions-map';

export type LeaveAccessUser = {
  id: string;
  employeeId?: number | null;
  roleName?: string | null;
  role?: string | null;
  companyAdminGranted?: boolean;
  permissions?: Record<string, string[]>;
};

function roleOf(user: LeaveAccessUser): string {
  return String(user.roleName ?? user.role ?? '');
}

/** Full leave admin: Superadmin, ITADMIN, company admins granted by Superadmin, or the RBAC toggle. */
export function isFullLeaveAdmin(user?: LeaveAccessUser | null): boolean {
  if (!user) return false;
  const role = roleOf(user);
  if (isSuperAdminRole(role) || isItAdminRole(role) || isSystemAdminRole(role)) return true;
  if (user.companyAdminGranted === true) return true;
  const acts = user.permissions?.LEAVE_FULL_ADMIN ?? [];
  return acts.includes('READ') || acts.includes('WRITE') || acts.includes('APPROVE') || acts.includes('DELETE');
}

export async function isFullLeaveAdminUserId(userId: string): Promise<boolean> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      roleId: true,
      companyAdminGranted: true,
      role: { select: { name: true } },
    },
  });
  if (!user) return false;
  if (isFullLeaveAdmin({
    id: userId,
    roleName: user.role?.name,
    companyAdminGranted: user.companyAdminGranted,
  })) {
    return true;
  }
  const { permissionsForUser } = await import('../auth/permissions-map');
  const live = await permissionsForUser(userId, user.roleId);
  return isFullLeaveAdmin({
    id: userId,
    roleName: user.role?.name,
    companyAdminGranted: user.companyAdminGranted,
    permissions: live?.permissions,
  });
}

export async function reporteeEmployeeIds(user: LeaveAccessUser): Promise<number[]> {
  const managerEmployeeId = Number(user.employeeId);
  const managerUserId = String(user.id ?? '');
  const or: Array<Record<string, unknown>> = [];
  if (Number.isFinite(managerEmployeeId) && managerEmployeeId > 0) {
    or.push(
      { firstReportingId: managerEmployeeId },
      { secondReportingId: managerEmployeeId },
      { thirdReportingId: managerEmployeeId },
    );
  }
  if (managerUserId) {
    or.push(
      { firstApproverUserId: managerUserId },
      { secondApproverUserId: managerUserId },
      { thirdApproverUserId: managerUserId },
    );
  }
  if (or.length === 0) return [];
  const rows = await prisma.employeeGeneralInfo.findMany({
    where: { OR: or },
    select: { employeeId: true },
  });
  return [...new Set(rows.map((r) => r.employeeId))];
}

export async function canViewLeaveApplication(
  user: LeaveAccessUser,
  application: { employeeId: number; approvalSteps?: Array<{ approverUserId: string | null }> },
): Promise<boolean> {
  if (isFullLeaveAdmin(user)) return true;
  if (user.employeeId && Number(user.employeeId) === application.employeeId) return true;
  const reportees = await reporteeEmployeeIds(user);
  if (reportees.includes(application.employeeId)) return true;
  return (application.approvalSteps ?? []).some((s) => s.approverUserId === user.id);
}

export async function ensureLeaveFullAdminModule(): Promise<void> {
  await prisma.systemModule.upsert({
    where: { key: 'LEAVE_FULL_ADMIN' },
    update: {
      name: 'Leave › Full Admin',
      description:
        'Full leave admin: all applications, settings, holidays, apply on behalf, and WFH configuration. Without this, leave access is limited to the person’s own reportings.',
      category: 'HRMS',
      parentKey: 'LEAVE',
      isFeature: true,
      sortOrder: 35,
      isActive: true,
    },
    create: {
      key: 'LEAVE_FULL_ADMIN',
      name: 'Leave › Full Admin',
      description:
        'Full leave admin: all applications, settings, holidays, apply on behalf, and WFH configuration. Without this, leave access is limited to the person’s own reportings.',
      category: 'HRMS',
      parentKey: 'LEAVE',
      isFeature: true,
      sortOrder: 35,
      isActive: true,
    },
  });

  const superRoles = (await prisma.role.findMany({ select: { id: true, name: true } }))
    .filter((role) => isSuperAdminRole(role.name));
  for (const role of superRoles) {
    await prisma.rolePermission.upsert({
      where: { roleId_moduleKey: { roleId: role.id, moduleKey: 'LEAVE_FULL_ADMIN' } },
      update: {
        canRead: true,
        canWrite: true,
        canApprove: true,
        canDelete: true,
        canExport: true,
        canAssign: true,
        canConfig: true,
      },
      create: {
        roleId: role.id,
        moduleKey: 'LEAVE_FULL_ADMIN',
        canRead: true,
        canWrite: true,
        canApprove: true,
        canDelete: true,
        canExport: true,
        canAssign: true,
        canConfig: true,
      },
    });
  }
}
