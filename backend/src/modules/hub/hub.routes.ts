import { Router, Request, Response, NextFunction } from 'express';
import fs from 'node:fs';
import path from 'node:path';
import multer from 'multer';
import { requirePermission, type PermissionAction } from '../../middleware/rbac';
import { hubController } from './hub.controller';
import { hubApiService } from './hub.service';
import { HubLeadImportError, hubLeadImportService } from './hub-lead-import.service';

export const hubRouter = Router();

function actionFor(method: string): PermissionAction {
  return ['POST', 'PUT', 'PATCH', 'DELETE'].includes(method) ? 'WRITE' : 'READ';
}

function requirePartners(req: Request, res: Response, next: NextFunction) {
  const user = (req as any).user;
  const roleUpper = String(user?.roleName || user?.role || '').toUpperCase();
  const isCpRole = roleUpper === 'CP' || roleUpper === 'PARTNER' || roleUpper.includes('CHANNEL_PARTNER');
  if (isCpRole && req.method === 'GET') {
    return next();
  }
  return requirePermission('CRM_PARTNERS', actionFor(req.method))(req, res, next);
}

hubRouter.use(requirePartners);

// Connectivity probe (must precede /:identifier)
hubRouter.get('/health', hubController.health);

// CP Hierarchy & Self Dashboard (must precede /:identifier)
hubRouter.get('/hierarchy', hubController.getHierarchy);
hubRouter.get('/my-dashboard', hubController.getMyDashboard);

// Trash / archived records (must precede /:identifier)
hubRouter.get('/trash', hubController.getTrash);
hubRouter.get('/trash/records', hubController.getTrash);

// CRM-managed Hub admins (must precede /:identifier)
hubRouter.get('/admins', hubController.getHubAdmins);
hubRouter.put('/admins', hubController.setHubAdmins);

// Configurable New CP display count for NB Hub (must precede /:identifier)
hubRouter.get('/new-cp-limit', hubController.getNewCpLimit);
hubRouter.put('/new-cp-limit', hubController.setNewCpLimit);

// Explicit profile endpoint
hubRouter.get('/profile', hubController.getPartnerByIdentifier);
hubRouter.get('/profile/:identifier', hubController.getPartnerByIdentifier);

// Collection operations
hubRouter.get('/', hubController.getPartners);
hubRouter.post('/', hubController.createPartner);
hubRouter.post('/bulk-delete', hubController.bulkDeletePartners);

// Item operations (fetch by email or username, update by ID, delete by ID)
hubRouter.get('/:identifier', hubController.getPartnerByIdentifier);
hubRouter.put('/:id', hubController.updatePartner);
hubRouter.patch('/:id/commission', hubController.updatePartnerCommission);
hubRouter.delete('/:id', hubController.deletePartner);

// =============================================================================
// Direct Bridge Router for standalone NB Hub app (authenticated via x-hub-bridge-key)
// =============================================================================
export const hubBridgeRouter = Router();

function requireHubBridgeKey(req: Request, res: Response, next: NextFunction) {
  const expected = (process.env.NB_HUB_BRIDGE_KEY || 'nb_hub_sync_2026_secure_key').trim();
  const provided = String(req.headers['x-hub-bridge-key'] || '').trim();
  if (!provided || provided !== expected) {
    return res.status(401).json({ success: false, message: 'Invalid NB Hub bridge key' });
  }
  return next();
}

hubBridgeRouter.use(requireHubBridgeKey);

hubBridgeRouter.get('/hierarchy', async (req: Request, res: Response) => {
  try {
    const search = req.query.search ? String(req.query.search) : undefined;
    const scope = req.query.scope ? String(req.query.scope) : undefined;
    const data = await hubApiService.getPartnersHierarchy({ search, scope });
    res.json({ success: true, data });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP hierarchy' });
  }
});

hubBridgeRouter.get('/my-clients', async (req: Request, res: Response) => {
  try {
    const partnerId = req.query.partnerId ? String(req.query.partnerId) : undefined;
    const identifier = req.query.identifier ? String(req.query.identifier) : undefined;
    const search = req.query.search ? String(req.query.search) : undefined;
    if (!partnerId && !identifier) {
      return res.status(400).json({ success: false, message: 'partnerId or identifier is required' });
    }
    const list = await hubApiService.getPartnersHierarchy({ partnerId, identifier, search });
    res.json({ success: true, data: list[0] ?? null });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP client data' });
  }
});

/**
 * Hub app: resolve an admin's granted profiles (CP / CA / MEMBER).
 * Admins must only show Hub sections matching these profiles.
 */
hubBridgeRouter.get('/admin-access', async (req: Request, res: Response) => {
  try {
    const code = String(
      req.query.employeeCode ||
        req.query.employee_code ||
        req.query.identifier ||
        req.query.username ||
        req.query.email ||
        req.query.employeeId ||
        '',
    ).trim();
    if (!code) {
      return res.status(400).json({ success: false, message: 'employeeCode is required' });
    }
    const { hubAdminsService } = await import('./hub-admins.service');
    const resolved = await hubAdminsService.resolveHubAdminByIdentifier(code);
    if (!resolved) {
      return res.json({
        success: true,
        data: {
          isAdmin: false,
          employeeCode: code,
          profiles: [] as string[],
        },
      });
    }
    const effectiveProfiles = resolved.profiles;
    res.json({
      success: true,
      data: {
        isAdmin: true,
        employeeCode: resolved.employeeCode,
        fullName: resolved.fullName,
        email: resolved.email,
        profiles: effectiveProfiles,
        uiSections: {
          showCpSection: effectiveProfiles.includes('CP'),
          showCaSection: effectiveProfiles.includes('CA'),
          showDsaSection: effectiveProfiles.includes('DSA'),
          showMemberSection: effectiveProfiles.includes('MEMBER'),
          allowedSections: effectiveProfiles,
        },
      },
    });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to resolve Hub admin access' });
  }
});

/** Hub app: list all active CRM-managed admins with profiles. */
hubBridgeRouter.get('/admins', async (_req: Request, res: Response) => {
  try {
    const { hubAdminsService } = await import('./hub-admins.service');
    res.json({ success: true, data: await hubAdminsService.list() });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to list Hub admins' });
  }
});

/** Hub app: fetch configurable New CP tab limit (x). */
hubBridgeRouter.get('/new-cp-limit', hubController.getNewCpLimit);

/** Hub app: fetch configurable Bronze / Silver / Gold CP tier thresholds & colors. */
hubBridgeRouter.get('/cp-tier-config', async (_req: Request, res: Response) => {
  try {
    res.json({ success: true, data: await hubApiService.getCpTierConfig() });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load CP tier config' });
  }
});

/** Hub app: update configurable Bronze / Silver / Gold CP tier thresholds & colors. */
hubBridgeRouter.put('/cp-tier-config', async (req: Request, res: Response) => {
  try {
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.body?.employeeId ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update CP tier settings' });
      }
    }
    const bronzeMinDeals = Number(req.body?.bronzeMinDeals ?? 1);
    const silverMinDeals = Number(req.body?.silverMinDeals ?? 3);
    const goldMinDeals = Number(req.body?.goldMinDeals ?? 6);
    if (!Number.isFinite(bronzeMinDeals) || !Number.isFinite(silverMinDeals) || !Number.isFinite(goldMinDeals)) {
      return res.status(400).json({ success: false, message: 'Tier deal thresholds must be valid numbers' });
    }
    const saved = await hubApiService.setCpTierConfig({
      bronzeMinDeals,
      silverMinDeals,
      goldMinDeals,
      bronzeLabel: req.body?.bronzeLabel,
      silverLabel: req.body?.silverLabel,
      goldLabel: req.body?.goldLabel,
      bronzeColor: req.body?.bronzeColor,
      silverColor: req.body?.silverColor,
      goldColor: req.body?.goldColor,
      updatedBy: employeeCode || 'NB Hub Admin',
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update CP tier config' });
  }
});

/** Hub app: blacklist or unblacklist a Channel Partner. */
hubBridgeRouter.patch('/partners/:id/blacklist', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const isBlacklisted = Boolean(req.body?.isBlacklisted ?? req.body?.blacklisted ?? true);
    const reason = req.body?.reason ? String(req.body.reason) : null;
    const actorName = req.body?.actorName ? String(req.body.actorName) : 'NB Hub Admin';
    const saved = await hubApiService.setPartnerBlacklist(partnerId, {
      isBlacklisted,
      reason,
      actorName,
      email: req.body?.email ?? undefined,
      phone: req.body?.phone ?? undefined,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update CP blacklist status' });
  }
});

/** Hub app: list active Visitor Desk buildings/sites for CP visit scheduling. */
hubBridgeRouter.get('/buildings', async (_req: Request, res: Response) => {
  try {
    const { prisma } = await import('../../config/prisma');
    const buildings = await (prisma as any).visitorBuilding.findMany({
      where: { isActive: true },
      select: { id: true, name: true, code: true, subOrganization: true },
      orderBy: { name: 'asc' },
    });
    res.json({ success: true, data: buildings });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to list buildings' });
  }
});

/** Hub app: allow CP/CA/DSA to schedule a customer site visit (shows in Visitor Desk Expected tab). */
hubBridgeRouter.post('/schedule-visit', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.body?.partnerId || '').trim();
    const identifier = String(req.body?.identifier || '').trim();
    const customerName = String(req.body?.customerName || '').trim();
    const rawPhone = String(req.body?.customerPhone || '').trim();
    const expectedAtRaw = req.body?.expectedAt;
    const leadId = req.body?.leadId ? String(req.body.leadId).trim() : undefined;
    const buildingId = req.body?.buildingId ? String(req.body.buildingId).trim() : undefined;
    const buildingName = req.body?.buildingName ? String(req.body.buildingName).trim() : undefined;
    const purpose = String(req.body?.purpose || 'Site Visit').trim() || 'Site Visit';
    const remarks = req.body?.remarks ? String(req.body.remarks).trim() : undefined;

    if (!customerName) {
      return res.status(400).json({ success: false, message: 'Customer name is required' });
    }
    const { normalizeIndianMobile, parseExpectedAt } = await import('../visitors/visitorSchedule');
    const phone = normalizeIndianMobile(rawPhone);
    if (!phone) {
      return res.status(400).json({ success: false, message: 'Valid 10-digit Indian mobile number is required' });
    }
    const expectedAt = parseExpectedAt(expectedAtRaw);
    if (!expectedAt) {
      return res.status(400).json({ success: false, message: 'Valid expectedAt date & time is required' });
    }

    const allPartners = await hubApiService.listAllPartnersEnriched();
    const partner = allPartners.find((p) => {
      if (partnerId && p.id === partnerId) return true;
      if (identifier) {
        const ident = identifier.toLowerCase();
        return (
          (p.email || '').toLowerCase() === ident ||
          (p.username || '').toLowerCase() === ident ||
          p.id.toLowerCase() === ident
        );
      }
      return false;
    });

    if (!partner) {
      return res.status(404).json({ success: false, message: 'Partner account not found' });
    }
    if ((partner as any).isBlacklisted || String(partner.status || '').toUpperCase() === 'BLACKLISTED') {
      return res.status(403).json({ success: false, message: 'Blacklisted partners cannot schedule site visits' });
    }

    const { prisma } = await import('../../config/prisma');
    let hostEmployeeId = partner.assigned_to_employee_id ? Number(partner.assigned_to_employee_id) : null;
    if (leadId) {
      const lead = await prisma.crmLead.findUnique({
        where: { id: leadId },
        select: { id: true, assignedToId: true },
      });
      if (lead?.assignedToId) hostEmployeeId = lead.assignedToId;
    }

    if (!hostEmployeeId) {
      const fallbackEmp = await prisma.employeeGeneralInfo.findFirst({
        where: { employee: { status: 'ACTIVE' } },
        select: { employeeId: true },
        orderBy: { employeeId: 'asc' },
      });
      hostEmployeeId = fallbackEmp?.employeeId ?? 1;
    }

    let resolvedBuildingName = buildingName;
    let resolvedBuildingId = buildingId;
    if (resolvedBuildingId && !resolvedBuildingName) {
      const b = await (prisma as any).visitorBuilding.findUnique({
        where: { id: resolvedBuildingId },
        select: { name: true },
      });
      resolvedBuildingName = b?.name || undefined;
    }

    const roleUpper = String(partner.role || 'CP').toUpperCase();
    const partnerRole = (roleUpper === 'CA' || roleUpper === 'DSA') ? roleUpper : 'CP';
    const visitorType = `${partnerRole}_CUSTOMER`;
    const cpDisplayName = partner.company_or_firm_name || partner.contact_person_name || 'Channel Partner';

    const { visitorService } = await import('../visitors/visitor.service');
    const visitor = await visitorService.preRegister(
      {
        visitorName: customerName,
        phoneNumber: phone,
        visitorType,
        partnerRole,
        referredByCpId: partner.id,
        referredByCpName: cpDisplayName,
        referredByPartnerPhone: partner.phone || undefined,
        crmLeadId: leadId,
        hostEmployeeId,
        assignedToEmployeeId: hostEmployeeId,
        currentlyHandledById: hostEmployeeId,
        expectedAt: expectedAt.toISOString(),
        buildingId: resolvedBuildingId,
        buildingName: resolvedBuildingName,
        purpose,
        remarks: remarks ? `[Scheduled by ${partnerRole}: ${cpDisplayName}] ${remarks}` : `Scheduled by ${partnerRole}: ${cpDisplayName}`,
        checkInNow: false,
      },
      undefined,
    );

    res.status(201).json({
      success: true,
      data: {
        visitor,
        entryCode: visitor?.entryCode || null,
        passNumber: visitor?.passNumber || null,
      },
    });
  } catch (err: any) {
    res.status(400).json({ success: false, message: err.message || 'Failed to schedule customer site visit' });
  }
});

/** Hub app: allow active Hub Admins to decide/update CP/CA/DSA commission rate. */
hubBridgeRouter.patch('/partners/:id/commission', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.body?.employeeId ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update partner commission' });
      }
    }
    const rawRate = req.body?.commissionRate ?? req.body?.commission_rate;
    const commissionRate = rawRate === null || rawRate === '' ? null : Number(rawRate);
    if (commissionRate !== null && (!Number.isFinite(commissionRate) || commissionRate < 0 || commissionRate > 100)) {
      return res.status(400).json({ success: false, message: 'commissionRate must be between 0 and 100' });
    }
    const commissionNotes =
      req.body?.commissionNotes ?? req.body?.commission_notes ?? undefined;
    const saved = await hubApiService.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      commissionRate,
      commissionNotes,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update partner commission' });
  }
});

/** Hub app: list active internal staff for CP/Lead assignment. */
hubBridgeRouter.get('/staff', async (_req: Request, res: Response) => {
  try {
    const { prisma } = await import('../../config/prisma');
    const employees = await prisma.employee.findMany({
      where: { status: 'ACTIVE', user: { isActive: true, deletedAt: null } },
      select: {
        id: true,
        generalInfo: { select: { fullName: true, employeeCode: true } },
        user: { select: { username: true } },
      },
      orderBy: { id: 'asc' },
      take: 400,
    });
    const list = employees.map((e) => {
      const empCode = e.generalInfo?.employeeCode || e.user?.username || String(e.id);
      return {
        id: e.id,
        employeeCode: empCode,
        fullName: e.generalInfo?.fullName || e.user?.username || `Employee ID ${empCode}`,
        department: '',
        designation: '',
      };
    });
    res.json({ success: true, data: list });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load staff' });
  }
});

/** Hub app: assign/unassign a partner to internal staff & optionally toggle status. */
hubBridgeRouter.patch('/partners/:id/assign', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const rawEmpId = req.body?.assignedToEmployeeId ?? req.body?.assigned_to_employee_id;
    const assignedToEmployeeId = rawEmpId === null || rawEmpId === '' ? null : Number(rawEmpId);
    const assignedToName =
      req.body?.assignedToName ?? req.body?.assigned_to_name ?? null;
    const status = req.body?.status ? String(req.body.status).toUpperCase() : undefined;

    if (status === 'ACTIVE' || status === 'INACTIVE') {
      await hubApiService.updatePartner(partnerId, { status }).catch(() => {});
    }

    const saved = await hubApiService.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      email: req.body?.email ?? undefined,
      phone: req.body?.phone ?? undefined,
      assignedToEmployeeId: Number.isFinite(assignedToEmployeeId as number)
        ? (assignedToEmployeeId as number)
        : null,
      assignedToName: assignedToName ? String(assignedToName) : null,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update partner assignment' });
  }
});

function sendHubLeadImportError(res: Response, err: any, fallback: string) {
  const status = err instanceof HubLeadImportError ? err.status : 400;
  return res.status(status).json({ success: false, message: err?.message || fallback });
}

async function createHubImportedLead(req: Request, res: Response, partnerIdFromPath?: string) {
  try {
    const body = { ...(req.body || {}) };
    if (partnerIdFromPath) {
      const existingId = String(body.hubPartnerId || body.hub_partner_id || body.partnerId || body.partner_id || '').trim();
      if (existingId && existingId !== partnerIdFromPath) {
        return res.status(400).json({ success: false, message: 'partnerId does not match hubPartnerId' });
      }
      body.hubPartnerId = partnerIdFromPath;
      body.partnerId = partnerIdFromPath;
      body.hub_partner_id = partnerIdFromPath;
    }
    const data = await hubLeadImportService.createHubLead(body);
    return res.json({ success: true, data });
  } catch (err: any) {
    return sendHubLeadImportError(res, err, 'Failed to create Hub lead');
  }
}

/** Hub app: create one CRM lead from an NB Hub Channel Partner client import. */
hubBridgeRouter.post('/leads', async (req: Request, res: Response) => {
  return createHubImportedLead(req, res);
});

hubBridgeRouter.post('/leads/create', async (req: Request, res: Response) => {
  return createHubImportedLead(req, res);
});

hubBridgeRouter.post('/leads/bulk', async (req: Request, res: Response) => {
  try {
    const leads = Array.isArray(req.body?.leads) ? req.body.leads : null;
    if (!leads) {
      return res.status(400).json({ success: false, message: 'leads array is required' });
    }
    const data = await hubLeadImportService.createHubLeadsBulk(leads);
    const allFailed = data.created.length === 0 && data.failed.length > 0;
    return res.status(allFailed ? data.failed[0].status : 200).json({
      success: data.failed.length === 0,
      data,
    });
  } catch (err: any) {
    return sendHubLeadImportError(res, err, 'Failed to create Hub leads');
  }
});

hubBridgeRouter.post('/partners/:partnerId/leads', async (req: Request, res: Response) => {
  const partnerId = String(req.params.partnerId || '').trim();
  if (!partnerId) {
    return res.status(400).json({ success: false, message: 'partnerId is required' });
  }
  return createHubImportedLead(req, res, partnerId);
});

/** Hub app: fast Redis-cached index of existing CP lead phones for duplicate detection. */
hubBridgeRouter.get('/lead-phones', async (_req: Request, res: Response) => {
  try {
    const index = await hubApiService.getLeadPhoneIndex();
    return res.json({ success: true, data: index });
  } catch (err: any) {
    return res.status(500).json({ success: false, message: err.message || 'Failed to load lead phone index' });
  }
});
/** Hub app: update a CRM lead's status (syncs directly with NB CRM). */
hubBridgeRouter.patch('/leads/:leadId/status', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const status = String(req.body?.status || '').trim().toUpperCase();
    const remarks = req.body?.remarks ? String(req.body.remarks).trim() : undefined;
    if (!leadId || !status) {
      return res.status(400).json({ success: false, message: 'leadId and status are required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const updated = await crmService.updateLeadStatus(
      leadId,
      status as any,
      { remarks },
      { role: 'ADMIN' },
    );
    return res.json({ success: true, data: updated });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to update lead status' });
  }
});

/** Hub app: transfer/reassign a CRM lead to another staff member (syncs directly with NB CRM). */
hubBridgeRouter.post('/leads/:leadId/transfer', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const targetEmployeeId = Number(req.body?.targetEmployeeId);
    const remarks = req.body?.remarks ? String(req.body.remarks).trim() : undefined;
    const actorName = req.body?.actorName ? String(req.body.actorName).trim() : 'NB Hub Admin';
    if (!leadId || !Number.isFinite(targetEmployeeId) || targetEmployeeId <= 0) {
      return res.status(400).json({ success: false, message: 'Valid leadId and targetEmployeeId are required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const updated = await crmService.transferLead(
      leadId,
      targetEmployeeId,
      remarks,
      { role: 'ADMIN', username: actorName },
    );
    return res.json({ success: true, data: updated });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to transfer lead' });
  }
});

/** Hub app: add a comment on a CRM lead (syncs directly with NB CRM & Visitor Desk). */
hubBridgeRouter.post('/leads/:leadId/comments', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const comment = String(req.body?.comment || '').trim();
    const actorName = req.body?.actorName ? String(req.body.actorName).trim() : 'NB Hub';
    if (!leadId || !comment) {
      return res.status(400).json({ success: false, message: 'leadId and comment are required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const updated = await crmService.addLeadComment(leadId, comment, { authorName: actorName });
    return res.json({ success: true, data: updated });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to add comment' });
  }
});

/** Hub app: schedule/add a follow-up on a CRM lead (syncs directly with NB CRM). */
hubBridgeRouter.post('/leads/:leadId/follow-ups', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const remarks = String(req.body?.remarks || '').trim();
    const scheduledDate = String(req.body?.scheduledDate || new Date().toISOString().split('T')[0]).trim();
    const scheduledTime = String(req.body?.scheduledTime || '11:00 AM').trim();
    const remindBeforeMinutes =
      req.body?.remindBeforeMinutes === null
        ? null
        : Number.isFinite(Number(req.body?.remindBeforeMinutes))
          ? Number(req.body.remindBeforeMinutes)
          : 10;
    if (!leadId || !remarks) {
      return res.status(400).json({ success: false, message: 'leadId and remarks are required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const followUp = await crmService.createFollowUp({
      leadId,
      scheduledDate,
      scheduledTime,
      remindBeforeMinutes,
      remarks,
    });
    return res.json({ success: true, data: followUp });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to add follow-up' });
  }
});

/** Hub app: move a single CRM lead to Bin (soft-delete). */
hubBridgeRouter.delete('/leads/:leadId', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    if (!leadId) {
      return res.status(400).json({ success: false, message: 'leadId is required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const deleted = await crmService.moveToBin(leadId, { role: 'ADMIN' });
    await hubApiService.invalidateHubCaches();
    return res.json({ success: true, data: deleted });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to delete lead' });
  }
});

/** Hub app: bulk move CRM leads to Bin (soft-delete). */
hubBridgeRouter.post('/leads/bulk-delete', async (req: Request, res: Response) => {
  try {
    const rawIds = Array.isArray(req.body?.leadIds) ? req.body.leadIds : [];
    const leadIds = rawIds.map((id: any) => String(id || '').trim()).filter(Boolean);
    if (!leadIds.length) {
      return res.status(400).json({ success: false, message: 'leadIds array is required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const result = await crmService.bulkMoveLeadsToBin(leadIds, { role: 'ADMIN' });
    await hubApiService.invalidateHubCaches();
    return res.json({ success: true, data: result });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to bulk delete leads' });
  }
});

// =============================================================================
// NB Hub Welcome Popup Configuration & Media Upload (Images + Videos)
// =============================================================================
const welcomeMediaUpload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 60 * 1024 * 1024 }, // 60 MB max for video/image uploads
});

hubBridgeRouter.get('/welcome-popup', async (_req: Request, res: Response) => {
  try {
    const config = await hubApiService.getWelcomePopupConfig();
    res.json({ success: true, data: config });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load welcome popup config' });
  }
});

/** Hub app: read NB Hub app version policy (controlled by CRM Superadmin). */
hubBridgeRouter.get('/version', async (_req: Request, res: Response) => {
  try {
    const policy = await hubApiService.getHubVersionPolicy();
    res.json({ success: true, data: policy });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load NB Hub version policy' });
  }
});

hubBridgeRouter.put('/welcome-popup', async (req: Request, res: Response) => {
  try {
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update welcome popup settings' });
      }
    }
    const saved = await hubApiService.setWelcomePopupConfig(
      req.body,
      req.body?.updatedBy || employeeCode || 'NB Hub Admin',
    );
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to save welcome popup config' });
  }
});

hubBridgeRouter.post(
  '/welcome-popup/media',
  welcomeMediaUpload.single('file'),
  async (req: Request, res: Response) => {
    try {
      const file = (req as any).file as Express.Multer.File | undefined;
      if (!file || !file.buffer) {
        return res.status(400).json({ success: false, message: 'No media file uploaded' });
      }
      const mime = String(file.mimetype || '').toLowerCase();
      const origName = String(file.originalname || 'media').replace(/[^a-zA-Z0-9._-]/g, '_');
      const ext = path.extname(origName).toLowerCase();
      const isVideo =
        mime.startsWith('video/') ||
        ['.mp4', '.webm', '.mov', '.m4v', '.ogg'].includes(ext);
      const isImage =
        mime.startsWith('image/') ||
        ['.png', '.jpg', '.jpeg', '.webp', '.gif'].includes(ext);

      if (!isVideo && !isImage) {
        return res.status(400).json({ success: false, message: 'Only image or video files are supported' });
      }

      const dir = path.join(process.cwd(), 'uploads', 'crm', 'hub-welcome');
      fs.mkdirSync(dir, { recursive: true });
      const filename = `${Date.now()}_${origName}`;
      const fullPath = path.join(dir, filename);
      fs.writeFileSync(fullPath, file.buffer);

      const url = `/uploads/crm/hub-welcome/${filename}`;
      res.status(201).json({
        success: true,
        data: {
          url,
          mediaType: isVideo ? 'video' : 'image',
          fileName: origName,
          sizeBytes: file.size,
        },
      });
    } catch (err: any) {
      res.status(500).json({ success: false, message: err.message || 'Failed to upload welcome popup media' });
    }
  },
);

/** Hub app: Parse uploaded Excel (.xlsx/.xls) or CSV file for bulk CP/CA/DSA/Member account creation. */
hubBridgeRouter.post('/parse-bulk-accounts', async (req: Request, res: Response) => {
  try {
    const fileBase64 = String(req.body?.fileBase64 || '').trim();
    if (!fileBase64) {
      return res.status(400).json({ success: false, message: 'fileBase64 is required' });
    }
    const XLSX = await import('xlsx');
    const cleanB64 = fileBase64.includes(',') ? fileBase64.split(',').pop()! : fileBase64;
    const buffer = Buffer.from(cleanB64, 'base64');
    const workbook = XLSX.read(buffer, { type: 'buffer' });
    const firstSheetName = workbook.SheetNames[0];
    if (!firstSheetName) {
      return res.status(400).json({ success: false, message: 'Uploaded workbook has no sheets' });
    }
    const rawRows = XLSX.utils.sheet_to_json<Record<string, any>>(workbook.Sheets[firstSheetName], {
      defval: '',
    });

    const normKey = (k: string) =>
      k.toLowerCase().trim().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');

    const pick = (mapped: Record<string, string>, keys: string[]) => {
      for (const k of keys) {
        const v = mapped[k];
        if (v !== undefined && String(v).trim().length > 0) {
          return String(v).trim();
        }
      }
      return '';
    };

    const rows = rawRows
      .map((r) => {
        const mapped: Record<string, string> = {};
        for (const [k, v] of Object.entries(r)) {
          mapped[normKey(k)] = String(v ?? '').trim();
        }
        return {
          email: pick(mapped, ['email', 'email_address', 'official_email', 'mail']),
          contact_person_name: pick(mapped, ['contact_person_name', 'contact_person', 'contact_name', 'full_name', 'name']),
          company_or_firm_name: pick(mapped, ['company_or_firm_name', 'firm_name', 'company_name', 'company', 'firm', 'agency_name']),
          phone: pick(mapped, ['phone', 'mobile', 'mobile_number', 'phone_number', 'contact_no', 'contact_number']),
          address: pick(mapped, ['address', 'office_address', 'registered_address']),
          city: pick(mapped, ['city', 'location']),
          pincode: pick(mapped, ['pincode', 'pin_code', 'pin', 'zip']),
          pan: pick(mapped, ['pan', 'pan_number', 'pan_no']).toUpperCase(),
          gstin: pick(mapped, ['gstin', 'gst', 'gstin_no', 'gst_number']).toUpperCase(),
          rera_no: pick(mapped, ['rera_no', 'rera', 'rera_registration_no']),
          website: pick(mapped, ['website', 'corporate_website', 'url']),
          icai_membership_no: pick(mapped, ['icai_membership_no', 'icai_no', 'membership_no']),
          cop_no: pick(mapped, ['cop_no', 'cop']),
        };
      })
      .filter((r) => r.email || r.contact_person_name || r.company_or_firm_name || r.phone);

    res.json({ success: true, data: rows });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to parse Excel/CSV file' });
  }
});

/** Hub app: Mark bulk-created accounts as requiring first-login password reset & profile completion. */
hubBridgeRouter.post('/bulk-onboarding-flags', async (req: Request, res: Response) => {
  try {
    const identifiers = Array.isArray(req.body?.identifiers)
      ? req.body.identifiers.map((x: any) => String(x || '').trim().toLowerCase()).filter(Boolean)
      : [];
    if (!identifiers.length) {
      return res.json({ success: true, count: 0 });
    }
    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_first_login_gate' } });
    let map: Record<string, any> = {};
    try {
      if (row?.value) map = JSON.parse(row.value) || {};
    } catch {
      map = {};
    }
    const nowIso = new Date().toISOString();
    for (const id of identifiers) {
      map[id] = { mustResetPassword: true, createdAt: nowIso };
    }
    await prisma.crmSetting.upsert({
      where: { key: 'nb_hub_first_login_gate' },
      update: { value: JSON.stringify(map), updatedBy: 'NB_HUB_BULK_IMPORT' },
      create: {
        key: 'nb_hub_first_login_gate',
        value: JSON.stringify(map),
        description: 'Tracks NB Hub bulk-created accounts that must reset password & complete profile on first login',
        updatedBy: 'NB_HUB_BULK_IMPORT',
      },
    });
    res.json({ success: true, count: identifiers.length });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to store first-login flags' });
  }
});

/** Hub app: Check if a user must reset password & complete profile on first login. */
hubBridgeRouter.get('/onboarding-gate/:identifier', async (req: Request, res: Response) => {
  try {
    const raw = Array.isArray(req.params.identifier) ? req.params.identifier[0] : req.params.identifier;
    const id = String(raw || '').trim().toLowerCase();
    if (!id) return res.json({ success: true, mustResetPassword: false });
    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_first_login_gate' } });
    if (!row?.value) return res.json({ success: true, mustResetPassword: false });
    const map = JSON.parse(row.value) || {};
    const entry = map[id];
    res.json({ success: true, mustResetPassword: Boolean(entry?.mustResetPassword) });
  } catch {
    res.json({ success: true, mustResetPassword: false });
  }
});

/** Hub app: Clear first-login gate after user resets password and completes pending profile fields. */
hubBridgeRouter.post('/complete-first-login', async (req: Request, res: Response) => {
  try {
    const identifiers = Array.isArray(req.body?.identifiers)
      ? req.body.identifiers.map((x: any) => String(x || '').trim().toLowerCase()).filter(Boolean)
      : [];
    if (!identifiers.length) return res.json({ success: true });
    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_first_login_gate' } });
    if (!row?.value) return res.json({ success: true });
    let map: Record<string, any> = {};
    try {
      map = JSON.parse(row.value) || {};
    } catch {
      map = {};
    }
    for (const id of identifiers) {
      delete map[id];
    }
    await prisma.crmSetting.update({
      where: { key: 'nb_hub_first_login_gate' },
      data: { value: JSON.stringify(map), updatedBy: 'NB_HUB_USER_COMPLETED' },
    });
    res.json({ success: true });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to clear first-login gate' });
  }
});

/** Hub app: Fetch support chat threads (for a specific partner/member OR scoped to an Admin's allowed profiles). */
hubBridgeRouter.get('/support/threads', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.query?.partnerId || '').trim();
    const identifier = String(req.query?.identifier || '').trim().toLowerCase();
    const adminCode = String(req.query?.adminCode || '').trim();
    const rawProfiles = String(req.query?.profiles || '').trim();

    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_support_threads' } });
    let threads: any[] = [];
    try {
      if (row?.value) threads = JSON.parse(row.value) || [];
    } catch {
      threads = [];
    }

    if (partnerId || identifier) {
      const match = threads.find(
        (t) =>
          (partnerId && String(t.partnerId || '').trim() === partnerId) ||
          (identifier && String(t.partnerEmail || '').trim().toLowerCase() === identifier),
      );
      return res.json({ success: true, data: match ? [match] : [] });
    }

    let allowedProfiles: string[] = [];
    if (adminCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const resolved = await hubAdminsService.resolveHubAdminByIdentifier(adminCode);
      allowedProfiles = resolved?.profiles || [];
    } else if (rawProfiles) {
      allowedProfiles = rawProfiles
        .split(',')
        .map((p) => p.trim().toUpperCase())
        .filter(Boolean);
    }
    const filtered = allowedProfiles.length > 0
      ? threads.filter((t) => allowedProfiles.includes(String(t.partnerRole || 'CP').toUpperCase()))
      : threads;
    filtered.sort((a, b) => String(b.updatedAt || '').localeCompare(String(a.updatedAt || '')));
    res.json({ success: true, data: filtered });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load support threads' });
  }
});

/** Hub app: Send a support message (partner -> auto-reply + notify profile admins; admin -> notify partner). */
hubBridgeRouter.post('/support/messages', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.body?.partnerId || '').trim();
    const partnerEmail = String(req.body?.partnerEmail || '').trim().toLowerCase();
    const partnerName = String(req.body?.partnerName || 'Partner').trim();
    const partnerRole = String(req.body?.partnerRole || 'CP').trim().toUpperCase();
    const partnerPhone = String(req.body?.partnerPhone || '').trim();
    const senderType = String(req.body?.senderType || 'PARTNER').trim().toUpperCase();
    const senderName = String(req.body?.senderName || partnerName).trim();
    const message = String(req.body?.message || '').trim();

    if ((!partnerId && !partnerEmail) || !message) {
      return res.status(400).json({ success: false, message: 'partnerId/partnerEmail and message are required' });
    }

    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_support_threads' } });
    let threads: any[] = [];
    try {
      if (row?.value) threads = JSON.parse(row.value) || [];
    } catch {
      threads = [];
    }

    let thread = threads.find(
      (t) =>
        (partnerId && String(t.partnerId || '').trim() === partnerId) ||
        (partnerEmail && String(t.partnerEmail || '').trim().toLowerCase() === partnerEmail),
    );
    const nowIso = new Date().toISOString();
    if (!thread) {
      thread = {
        id: `sup_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
        partnerId: partnerId || partnerEmail,
        partnerName,
        partnerRole,
        partnerEmail,
        partnerPhone,
        unreadByAdmin: 0,
        unreadByPartner: 0,
        updatedAt: nowIso,
        messages: [],
      };
      threads.push(thread);
    } else {
      if (partnerName) thread.partnerName = partnerName;
      if (partnerRole) thread.partnerRole = partnerRole;
      if (partnerPhone) thread.partnerPhone = partnerPhone;
    }

    thread.messages.push({
      id: `msg_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
      senderType,
      senderName,
      message,
      createdAt: nowIso,
    });
    thread.updatedAt = nowIso;

    if (senderType === 'PARTNER') {
      thread.unreadByAdmin = Number(thread.unreadByAdmin || 0) + 1;
      const hasAutoReplied = thread.messages.some(
        (m: any) => String(m?.senderType || '').toUpperCase() === 'SYSTEM',
      );
      if (!hasAutoReplied) {
        thread.messages.push({
          id: `sys_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
          senderType: 'SYSTEM',
          senderName: 'NB Hub Support',
          message: 'Thank you for contacting NB Hub Support. We have received your message and our team will contact you soon.',
          createdAt: new Date(Date.now() + 1).toISOString(),
        });
      }

      // Notify all Admins responsible for this partnerRole
      try {
        const { hubAdminsService } = await import('./hub-admins.service');
        const { admins } = await hubAdminsService.list();
        const matchingAdmins = admins.filter(
          (a: any) => a.isActive && Array.isArray(a.profiles) && a.profiles.includes(partnerRole),
        );
        const directUserIds = matchingAdmins
          .map((a: any) => String(a.userId || '').trim())
          .filter(Boolean);
        const targetCodes = matchingAdmins
          .map((a: any) => String(a.employeeCode || '').trim())
          .filter(Boolean);
        let empUserIds: string[] = [];
        if (targetCodes.length > 0) {
          const infos = await prisma.employeeGeneralInfo.findMany({
            where: { employeeCode: { in: targetCodes } },
            select: { employeeId: true },
          });
          const empIds = infos.map((i) => i.employeeId).filter((id) => Number.isFinite(id));
          if (empIds.length > 0) {
            const employees = await prisma.employee.findMany({
              where: { id: { in: empIds } },
              select: { userId: true },
            });
            empUserIds = employees.map((e) => e.userId).filter((u): u is string => Boolean(u));
          }
        }
        const userIds = [...new Set([...directUserIds, ...empUserIds])];
        if (userIds.length > 0) {
          await prisma.userNotification.createMany({
            data: userIds.map((uid) => ({
              userId: uid,
              title: `NB Hub Support (${partnerRole}): ${partnerName}`,
              body: message.length > 120 ? `${message.slice(0, 117)}...` : message,
              kind: 'support',
              path: '/crm/hub',
            })),
          });
          try {
            const { getIo } = await import('../collaboration/socket');
            const io = getIo();
            if (io) {
              for (const uid of userIds) {
                io.to(`user:${uid}`).emit('push_notify', {
                  title: `NB Hub Support (${partnerRole}): ${partnerName}`,
                  body: message,
                });
              }
            }
          } catch {}
        }
      } catch {}
    } else if (senderType === 'ADMIN') {
      thread.unreadByAdmin = 0;
      thread.unreadByPartner = Number(thread.unreadByPartner || 0) + 1;
    }

    await prisma.crmSetting.upsert({
      where: { key: 'nb_hub_support_threads' },
      update: { value: JSON.stringify(threads), updatedBy: senderName },
      create: {
        key: 'nb_hub_support_threads',
        value: JSON.stringify(threads),
        description: 'NB Hub support chat threads per partner/member',
        updatedBy: senderName,
      },
    });

    res.json({ success: true, data: thread });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to send support message' });
  }
});

/** Hub app: Mark a support thread as read for PARTNER or ADMIN. */
hubBridgeRouter.post('/support/read', async (req: Request, res: Response) => {
  try {
    const threadId = String(req.body?.threadId || '').trim();
    const readerType = String(req.body?.readerType || 'PARTNER').trim().toUpperCase();
    if (!threadId) return res.json({ success: true });
    const { prisma } = await import('../../config/prisma');
    const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_support_threads' } });
    if (!row?.value) return res.json({ success: true });
    const threads = JSON.parse(row.value) || [];
    const thread = threads.find((t: any) => t.id === threadId);
    if (thread) {
      if (readerType === 'ADMIN') thread.unreadByAdmin = 0;
      else thread.unreadByPartner = 0;
      await prisma.crmSetting.update({
        where: { key: 'nb_hub_support_threads' },
        data: { value: JSON.stringify(threads), updatedBy: readerType },
      });
    }
    res.json({ success: true });
  } catch {
    res.json({ success: true });
  }
});
