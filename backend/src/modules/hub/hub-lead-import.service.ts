import crypto from 'crypto';
import { CrmLeadStatus } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { crmService } from '../crm/crm.service';
import { notifyNewOrAllocatedLead } from '../crm/crmLeadNotify';
import { normalizePhoneWithCountryCode } from '../crm/phone.util';
import { hubApiService } from './hub.service';
import type { HubPartner } from './hub.types';

const DEFAULT_CAMPAIGN_NAME = 'Visitor Desk';
const DEFAULT_SOURCE_PATTERN = 'CP-{channelPartnerName}';
const SCOPE = 'NB_DEVELOPER';

export class HubLeadImportError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = 'HubLeadImportError';
    this.status = status;
  }
}

export type HubLeadImportResult = {
  id: string;
  name: string;
  phone: string;
  hubPartnerId: string;
  channelPartnerName: string;
  campaignName: string;
  leadSource: string;
  status: string;
};

function firstString(...values: unknown[]): string {
  for (const value of values) {
    const text = String(value ?? '').trim();
    if (text) return text;
  }
  return '';
}

function last10Digits(raw?: string | null): string {
  const digits = String(raw || '').replace(/\D/g, '');
  return digits.length > 10 ? digits.slice(-10) : digits;
}

function isCpRole(role?: string | null): boolean {
  const normalized = String(role || '')
    .trim()
    .toUpperCase()
    .replace(/[_-]+/g, ' ')
    .replace(/\s+/g, ' ');
  return normalized === 'CP' || normalized === 'CHANNEL PARTNER';
}

function parseBool(raw: unknown, fallback: boolean): boolean {
  if (raw === undefined || raw === null || raw === '') return fallback;
  if (typeof raw === 'boolean') return raw;
  const text = String(raw).trim().toLowerCase();
  if (['true', '1', 'yes', 'on'].includes(text)) return true;
  if (['false', '0', 'no', 'off'].includes(text)) return false;
  return fallback;
}

function partnerDisplayName(partner: HubPartner, payloadName?: string): string {
  return firstString(
    partner.company_or_firm_name,
    partner.contact_person_name,
    payloadName,
    partner.username,
    partner.email,
  );
}

async function loadHubImportSettings() {
  const settings = await crmService.getSettings(SCOPE);
  const campaignName =
    firstString(settings.hub_import_campaign_name, settings.hubImportCampaignName) || DEFAULT_CAMPAIGN_NAME;
  const sourcePattern =
    firstString(settings.hub_import_lead_source_pattern, settings.hubImportLeadSourcePattern) ||
    DEFAULT_SOURCE_PATTERN;
  const rejectDuplicates = parseBool(
    settings.hub_import_reject_duplicates ?? settings.hubImportRejectDuplicates,
    true,
  );
  return { campaignName, sourcePattern, rejectDuplicates };
}

async function lookupOnboardingTable(hubPartnerId: string): Promise<HubPartner | null> {
  try {
    const tables = await prisma.$queryRawUnsafe<Array<{ table_name: string }>>(
      `SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'app2_onboarding' LIMIT 1`,
    );
    if (!tables.length) return null;
    const rows = await prisma.$queryRawUnsafe<Array<Record<string, any>>>(
      `SELECT * FROM app2_onboarding WHERE CAST(id AS text) = $1 LIMIT 1`,
      hubPartnerId,
    );
    const row = rows[0];
    if (!row) return null;
    return {
      id: String(row.id ?? hubPartnerId),
      role: String(row.role ?? row.partner_role ?? row.partnerRole ?? '').toUpperCase(),
      email: String(row.email ?? ''),
      username: String(row.username ?? row.email ?? ''),
      phone: row.phone != null ? String(row.phone) : undefined,
      company_or_firm_name:
        row.company_or_firm_name ?? row.companyOrFirmName ?? row.firm_name ?? row.firmName ?? undefined,
      contact_person_name:
        row.contact_person_name ?? row.contactPersonName ?? row.name ?? row.full_name ?? undefined,
      nature_of_business: [],
      areas_of_practice: [],
      status: String(row.status ?? 'ACTIVE').toUpperCase(),
      permission_level: String(row.permission_level ?? row.permissionLevel ?? 'READ_ONLY'),
      created_at: String(row.created_at ?? row.createdAt ?? ''),
      updated_at: String(row.updated_at ?? row.updatedAt ?? ''),
    };
  } catch {
    return null;
  }
}

async function resolveChannelPartner(hubPartnerId: string): Promise<HubPartner> {
  const fromTable = await lookupOnboardingTable(hubPartnerId);
  const fromApi = fromTable ? null : await hubApiService.getPartnerById(hubPartnerId);
  const partner = fromTable || fromApi;
  if (!partner) {
    throw new HubLeadImportError(400, 'hubPartnerId does not belong to a Channel Partner');
  }
  if (!isCpRole(partner.role)) {
    throw new HubLeadImportError(400, 'Only Channel Partner leads can be imported from Hub');
  }
  return partner;
}

async function ensureHubImportCampaign(campaignName: string) {
  const existing = await prisma.crmCampaign.findFirst({
    where: {
      scope: SCOPE,
      module: 'PRE_SALES',
      name: { equals: campaignName, mode: 'insensitive' },
    },
    orderBy: { createdAt: 'asc' },
  });
  if (existing) {
    if (!existing.isActive) {
      return prisma.crmCampaign.update({
        where: { id: existing.id },
        data: { isActive: true },
      });
    }
    return existing;
  }

  const codeBase = campaignName
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, 40);
  const code = `HUB_${codeBase || 'IMPORT'}_${Date.now().toString().slice(-6)}`;
  try {
    return await prisma.crmCampaign.create({
      data: {
        name: campaignName,
        code,
        description: 'Leads imported from NB Hub Channel Partner clients',
        webhookToken: crypto.randomBytes(12).toString('hex'),
        module: 'PRE_SALES',
        scope: SCOPE,
        isActive: true,
      },
    });
  } catch (err: any) {
    if (err?.code === 'P2002') {
      const raced = await prisma.crmCampaign.findFirst({
        where: {
          scope: SCOPE,
          module: 'PRE_SALES',
          name: { equals: campaignName, mode: 'insensitive' },
        },
      });
      if (raced) return raced;
    }
    throw err;
  }
}

function buildLeadSource(pattern: string, channelPartnerName: string): string {
  const source = pattern
    .replace(/\{channelPartnerName\}/gi, channelPartnerName)
    .replace(/\{name\}/gi, channelPartnerName)
    .trim();
  return source || `CP-${channelPartnerName}`;
}

async function findDuplicateLead(nationalNumber: string) {
  const candidates = await prisma.crmLead.findMany({
    where: {
      scope: SCOPE,
      isDeleted: false,
      phone: { contains: nationalNumber },
    },
    select: { id: true, name: true, phone: true, status: true, customFields: true },
    take: 25,
  });
  return (
    candidates.find((lead) => {
      const cf = (lead.customFields as Record<string, any>) || {};
      const leadPhone = last10Digits(lead.phone) || last10Digits(cf.phone);
      return leadPhone === nationalNumber;
    }) || null
  );
}

function normalizeStatus(raw?: string | null): CrmLeadStatus {
  const status = String(raw || '')
    .trim()
    .toUpperCase();
  if (status && (Object.values(CrmLeadStatus) as string[]).includes(status)) {
    return status as CrmLeadStatus;
  }
  return CrmLeadStatus.NOT_STARTED;
}

export const hubLeadImportService = {
  async createHubLead(payload: Record<string, any>): Promise<HubLeadImportResult> {
    const customIn =
      payload?.customFields && typeof payload.customFields === 'object' && !Array.isArray(payload.customFields)
        ? { ...payload.customFields }
        : {};

    const name = firstString(payload.name, payload.clientName, payload.client_name, customIn.name);
    const rawPhone = firstString(payload.phone, payload.mobile, payload.phoneNumber, customIn.phone);
    const hubPartnerId = firstString(
      payload.hubPartnerId,
      payload.hub_partner_id,
      payload.partnerId,
      payload.partner_id,
      customIn.hubPartnerId,
    );

    if (!name) throw new HubLeadImportError(400, 'name is required');
    if (!rawPhone) throw new HubLeadImportError(400, 'phone is required');
    if (!hubPartnerId) throw new HubLeadImportError(400, 'hubPartnerId is required');

    const payloadRole = firstString(payload.partnerRole, payload.partner_role, customIn.partnerRole);
    if (payloadRole && !isCpRole(payloadRole)) {
      throw new HubLeadImportError(400, 'Only Channel Partner leads can be imported from Hub');
    }

    const countryCode = firstString(payload.countryCode, payload.country_code, customIn.countryCode, '+91') || '+91';
    const norm = normalizePhoneWithCountryCode(rawPhone, countryCode);
    const nationalNumber = last10Digits(norm.nationalNumber || rawPhone);
    if (nationalNumber.length !== 10) {
      throw new HubLeadImportError(400, 'phone must be a 10-digit mobile number');
    }

    const partner = await resolveChannelPartner(hubPartnerId);
    const channelPartnerName = partnerDisplayName(
      partner,
      firstString(payload.channelPartnerName, payload.channel_partner_name, customIn.CP_Firm_Name),
    );
    if (!channelPartnerName) {
      throw new HubLeadImportError(400, 'Channel Partner name is required');
    }

    const { campaignName, sourcePattern, rejectDuplicates } = await loadHubImportSettings();
    const campaign = await ensureHubImportCampaign(campaignName);
    const leadSource = buildLeadSource(sourcePattern, channelPartnerName);

    const allowDuplicate = parseBool(payload.allowDuplicate ?? payload.allow_duplicate, false);
    const duplicate = await findDuplicateLead(nationalNumber);
    if (duplicate && (rejectDuplicates || !allowDuplicate)) {
      throw new HubLeadImportError(
        409,
        `Duplicate lead: mobile ${nationalNumber} already exists ("${duplicate.name || 'Unnamed'}", Status: ${duplicate.status}). ID: ${duplicate.id}`,
      );
    }

    const email = firstString(payload.email, customIn.email);
    const city = firstString(payload.city, customIn.city);
    const projectName = firstString(payload.projectName, payload.project_name, customIn.projectName, customIn.project_name);
    const notes = firstString(payload.notes, payload.remarks, customIn.notes, customIn.remarks, customIn.Notes);
    const channelPartnerPhone = firstString(
      payload.channelPartnerPhone,
      payload.channel_partner_phone,
      customIn.channelPartnerPhone,
      partner.phone,
    );
    const channelPartnerEmail = firstString(
      payload.channelPartnerEmail,
      payload.channel_partner_email,
      customIn.channelPartnerEmail,
      partner.email,
    );

    const customFields: Record<string, any> = {
      ...customIn,
      countryCode: '+91',
      email: email || customIn.email || '',
      city: city || customIn.city || '',
      projectName: projectName || customIn.projectName || '',
      project_name: projectName || customIn.project_name || '',
      notes: notes || customIn.notes || '',
      remarks: notes || customIn.remarks || '',
      Notes: notes || customIn.Notes || '',
      hubPartnerId,
      hub_partner_id: hubPartnerId,
      channelPartnerName,
      channel_partner_name: channelPartnerName,
      channelPartnerPhone,
      channelPartnerEmail,
      CP_Firm_Name: firstString(customIn.CP_Firm_Name, channelPartnerName),
      partnerRole: 'CP',
      campaignName: campaign.name,
      leadSource,
      lead_source: leadSource,
      source: leadSource,
      importedFromHub: true,
      createdByName: 'NB Hub',
    };

    const created = await prisma.crmLead.create({
      data: {
        scope: SCOPE,
        campaignId: campaign.id,
        phone: nationalNumber,
        name,
        status: normalizeStatus(payload.status),
        customFields,
        leadSource,
        channelPartnerName,
        hubPartnerId,
        assignedToId: null,
        telecallerId: null,
      },
    });

    void notifyNewOrAllocatedLead({
      leadId: created.id,
      leadName: created.name,
      phone: created.phone,
      telecallerEmployeeId: null,
      scope: SCOPE,
      campaignName: campaign.name,
      reason: 'excel',
    });

    return {
      id: created.id,
      name: created.name || name,
      phone: created.phone,
      hubPartnerId,
      channelPartnerName,
      campaignName: campaign.name,
      leadSource,
      status: created.status,
    };
  },

  async createHubLeadsBulk(payloads: Record<string, any>[]): Promise<{
    created: HubLeadImportResult[];
    failed: Array<{ index: number; status: number; message: string }>;
  }> {
    const created: HubLeadImportResult[] = [];
    const failed: Array<{ index: number; status: number; message: string }> = [];
    for (let i = 0; i < payloads.length; i++) {
      try {
        created.push(await this.createHubLead(payloads[i] || {}));
      } catch (err: any) {
        failed.push({
          index: i,
          status: err instanceof HubLeadImportError ? err.status : 400,
          message: err?.message || 'Failed to create Hub lead',
        });
      }
    }
    return { created, failed };
  },
};
