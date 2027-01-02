import { env } from '../../config/env';
import { prisma } from '../../config/prisma';
import { redis, connectRedis } from '../../config/redis';
import {
  HubPartner,
  HubTrashRecord,
  HubApiResponse,
  CreateHubPartnerDto,
  UpdateHubPartnerDto,
} from './hub.types';

function last10Digits(raw?: string | null): string {
  const digits = String(raw || '').replace(/\D/g, '');
  return digits.length > 10 ? digits.slice(-10) : digits;
}

function asStringList(raw: unknown): string[] {
  if (raw == null) return [];
  if (Array.isArray(raw)) {
    return raw.map((e) => String(e).trim()).filter(Boolean);
  }
  if (typeof raw === 'string') {
    return raw
      .split(/[,;|]/)
      .map((e) => e.trim())
      .filter(Boolean);
  }
  return [];
}

export class HubApiService {
  private readonly baseUrl: string;
  private readonly timeoutMs: number;

  private static readonly REDIS_PARTNERS_KEY = 'nb_hub:partners:all';
  private static readonly REDIS_HIERARCHY_KEY = 'nb_hub:hierarchy:all';
  private static readonly REDIS_LEAD_PHONES_KEY = 'nb_hub:lead_phones';

  private async _redisGetJson<T>(key: string): Promise<T | null> {
    try {
      await connectRedis();
      if (!redis.isOpen) return null;
      const raw = await redis.get(key);
      if (!raw) return null;
      return JSON.parse(raw) as T;
    } catch {
      return null;
    }
  }

  private async _redisSetJson(key: string, value: unknown, ttlSeconds: number): Promise<void> {
    try {
      await connectRedis();
      if (!redis.isOpen) return;
      await redis.set(key, JSON.stringify(value), { EX: ttlSeconds });
    } catch {}
  }

  async invalidateHubCaches(): Promise<void> {
    try {
      await connectRedis();
      if (!redis.isOpen) return;
      await redis.del([
        HubApiService.REDIS_PARTNERS_KEY,
        HubApiService.REDIS_HIERARCHY_KEY,
        HubApiService.REDIS_LEAD_PHONES_KEY,
      ]);
    } catch {}
  }

  async getLeadPhoneIndex(): Promise<Record<string, { id: string; name: string; hubPartnerId: string | null; channelPartnerName: string | null }>> {
    const cached = await this._redisGetJson<Record<string, { id: string; name: string; hubPartnerId: string | null; channelPartnerName: string | null }>>(
      HubApiService.REDIS_LEAD_PHONES_KEY,
    );
    if (cached) return cached;

    const rows = await prisma.crmLead.findMany({
      where: {
        isDeleted: false,
        campaignId: { not: null },
        OR: [
          { hubPartnerId: { not: null } },
          { channelPartnerName: { not: null } },
          { leadSource: { contains: 'channel', mode: 'insensitive' } },
        ],
      },
      select: {
        id: true,
        name: true,
        phone: true,
        hubPartnerId: true,
        channelPartnerName: true,
      },
    });

    const index: Record<string, { id: string; name: string; hubPartnerId: string | null; channelPartnerName: string | null }> = {};
    for (const r of rows) {
      const tail = last10Digits(r.phone);
      if (tail.length < 10 || index[tail]) continue;
      index[tail] = {
        id: r.id,
        name: (r.name || 'Lead').trim(),
        hubPartnerId: r.hubPartnerId || null,
        channelPartnerName: r.channelPartnerName || null,
      };
    }
    await this._redisSetJson(HubApiService.REDIS_LEAD_PHONES_KEY, index, 45);
    return index;
  }

  constructor(baseUrl?: string, timeoutMs = 10000) {
    const raw =
      baseUrl ||
      env.NB_HUB_API_URL ||
      process.env.NB_HUB_API_URL ||
      'https://crm.nbsince1946.com/hub-api/api';
    this.baseUrl = raw.trim().replace(/\/+$/, '');
    this.timeoutMs = timeoutMs;
  }

  getBaseUrl(): string {
    return this.baseUrl;
  }

  private async requestOnce<T>(
    baseUrl: string,
    endpoint: string,
    options: RequestInit = {},
  ): Promise<HubApiResponse<T>> {
    const url = `${baseUrl}${endpoint.startsWith('/') ? '' : '/'}${endpoint}`;
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);

    try {
      const response = await fetch(url, {
        ...options,
        signal: controller.signal,
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
          ...(options.headers || {}),
        },
      });

      const body = await response.json().catch(() => null);

      if (!response.ok) {
        const errorMsg =
          body?.message || body?.error || `Hub API responded with HTTP status ${response.status}`;
        throw new Error(errorMsg);
      }

      return body as HubApiResponse<T>;
    } catch (err: any) {
      if (err.name === 'AbortError') {
        throw new Error(`NB Hub API timed out after ${this.timeoutMs / 1000}s on ${endpoint}`);
      }
      throw err;
    } finally {
      clearTimeout(timeout);
    }
  }

  private isHubNetworkError(err: any): boolean {
    const text = `${err?.message || ''} ${err?.cause?.code || ''} ${err?.cause?.message || ''}`;
    return /ENOTFOUND|ECONNREFUSED|EAI_AGAIN|fetch failed|timed out|could not be resolved|getaddrinfo|network/i.test(
      text,
    );
  }

  private async request<T>(endpoint: string, options: RequestInit = {}): Promise<HubApiResponse<T>> {
    const fallbackBase = 'https://crm.nbsince1946.com/hub-api/api';
    try {
      return await this.requestOnce<T>(this.baseUrl, endpoint, options);
    } catch (err: any) {
      if (this.baseUrl !== fallbackBase && this.isHubNetworkError(err)) {
        console.warn(
          `[HubApiService] ${this.baseUrl} unreachable (${err.message || err}); retrying ${fallbackBase}${endpoint}`,
        );
        try {
          return await this.requestOnce<T>(fallbackBase, endpoint, options);
        } catch (fallbackErr: any) {
          console.error(`[HubApiService Error] Failed on ${endpoint}:`, fallbackErr.message || fallbackErr);
          throw fallbackErr;
        }
      }
      console.error(`[HubApiService Error] Failed on ${endpoint}:`, err.message || err);
      throw err;
    }
  }

  /**
   * Lightweight connectivity check against Hub onboarding list.
   */
  async healthCheck(): Promise<{ ok: boolean; baseUrl: string; count?: number; message?: string }> {
    try {
      const partners = await this.getAllPartners();
      return { ok: true, baseUrl: this.baseUrl, count: partners.length };
    } catch (err: any) {
      return {
        ok: false,
        baseUrl: this.baseUrl,
        message: err?.message || 'Hub API unreachable',
      };
    }
  }

  /**
   * Fetch all active NB Hub onboarding partners.
   */
  async getAllPartners(): Promise<HubPartner[]> {
    const res = await this.request<HubPartner[]>('/admin/onboarding', {
      method: 'GET',
    });
    return (res.data || []).map((p) => this.normalizePartnerResponse(p));
  }

  /**
   * Fetch one onboarding partner by Hub id.
   */
  async getPartnerById(id: string): Promise<HubPartner | null> {
    const pid = String(id || '').trim();
    if (!pid) return null;
    try {
      const all = await this.getAllPartners();
      return all.find((p) => String(p.id) === pid) || null;
    } catch {
      return null;
    }
  }

  /**
   * Fetch a specific partner/user profile by username or email.
   */
  async getPartnerByEmailOrUsername(identifier: string): Promise<HubPartner | null> {
    if (!identifier) return null;
    const res = await this.request<HubPartner>(
      `/user/profile?identifier=${encodeURIComponent(identifier)}`,
      {
        method: 'GET',
      },
    );
    const raw = res.user || res.data || null;
    return raw ? this.normalizePartnerResponse(raw) : null;
  }

  /** Map Hub response into a consistent snake_case + dual-alias shape for CRM clients. */
  private normalizePartnerResponse(raw: any): HubPartner {
    const p = raw && typeof raw === 'object' ? raw : {};
    const nature = asStringList(p.nature_of_business ?? p.natureOfBusiness);
    const areas = asStringList(p.areas_of_practice ?? p.areasOfPractice);
    return {
      ...p,
      id: String(p.id ?? ''),
      role: String(p.role ?? 'CP').toUpperCase(),
      email: String(p.email ?? ''),
      username: String(p.username ?? ''),
      phone: p.phone != null ? String(p.phone) : undefined,
      company_or_firm_name:
        p.company_or_firm_name ?? p.companyOrFirmName ?? p.firmName ?? p.companyName ?? undefined,
      contact_person_name:
        p.contact_person_name ?? p.contactPersonName ?? p.name ?? p.fullName ?? undefined,
      company_logo: p.company_logo ?? p.companyLogo ?? undefined,
      professional_stream: p.professional_stream ?? p.professionalStream ?? undefined,
      constitution: p.constitution ?? undefined,
      icai_membership_no: p.icai_membership_no ?? p.icaiMembershipNo ?? undefined,
      cop_no: p.cop_no ?? p.copNo ?? undefined,
      pan: p.pan ?? undefined,
      gstin: p.gstin ?? undefined,
      rera_no: p.rera_no ?? p.reraNo ?? undefined,
      date_of_incorporation: p.date_of_incorporation ?? p.dateOfIncorporation ?? undefined,
      address: p.address ?? undefined,
      city: p.city ?? undefined,
      pincode: p.pincode ?? undefined,
      website: p.website ?? undefined,
      nature_of_business: nature,
      areas_of_practice: areas,
      declaration_accepted:
        p.declaration_accepted === true ||
        p.declarationAccepted === true ||
        p.declaration_accepted === 1,
      status: String(p.status ?? 'ACTIVE').toUpperCase(),
      permission_level: String(p.permission_level ?? p.permissionLevel ?? 'READ_ONLY'),
      assigned_to_employee_id:
        p.assigned_to_employee_id ?? p.assignedToEmployeeId ?? null,
      assigned_to_name:
        p.assigned_to_name ?? p.assignedToName ?? null,
      onboarded_by_employee_id:
        p.onboarded_by_employee_id ?? p.onboardedByEmployeeId ?? null,
      onboarded_by_name:
        p.onboarded_by_name ?? p.onboardedByName ?? null,
      is_new_cp: p.is_new_cp === true || p.isNewCp === true,
      created_at: String(p.created_at ?? p.createdAt ?? ''),
      updated_at: String(p.updated_at ?? p.updatedAt ?? ''),
    };
  }

  private normalizePartnerPayload(payload: any) {
    const p = { ...(payload || {}) };
    const firm = p.companyOrFirmName || p.company_or_firm_name || p.firmName || '';
    const contact = p.contactPersonName || p.contact_person_name || p.name || '';
    const email = (p.email || '').toString().trim().toLowerCase();
    const username = (p.username || '').toString().trim();
    const password = (p.password || '').toString();
    const logo = (p.company_logo || p.companyLogo || '').toString().trim();
    const nature = asStringList(p.nature_of_business ?? p.natureOfBusiness);
    const areas = asStringList(p.areas_of_practice ?? p.areasOfPractice);
    const doi = (p.date_of_incorporation || p.dateOfIncorporation || '').toString().trim();
    const permission = (p.permissionLevel || p.permission_level || 'READ_ONLY').toString();

    const out: Record<string, any> = {
      ...p,
      email,
      username,
      companyOrFirmName: firm,
      company_or_firm_name: firm,
      contactPersonName: contact,
      contact_person_name: contact,
      name: contact || firm,
      role: (p.role || 'CP').toString().toUpperCase(),
      status: (p.status || 'ACTIVE').toString().toUpperCase(),
      permissionLevel: permission,
      permission_level: permission,
      declarationAccepted: p.declarationAccepted !== false && p.declaration_accepted !== false,
      declaration_accepted: p.declarationAccepted !== false && p.declaration_accepted !== false,
      professional_stream: p.professional_stream || p.professionalStream || '',
      professionalStream: p.professional_stream || p.professionalStream || '',
      constitution: p.constitution || '',
      icai_membership_no: p.icai_membership_no || p.icaiMembershipNo || '',
      icaiMembershipNo: p.icai_membership_no || p.icaiMembershipNo || '',
      cop_no: p.cop_no || p.copNo || '',
      copNo: p.cop_no || p.copNo || '',
      pan: (p.pan || '').toString().toUpperCase(),
      gstin: (p.gstin || '').toString().toUpperCase(),
      rera_no: p.rera_no || p.reraNo || '',
      reraNo: p.rera_no || p.reraNo || '',
      date_of_incorporation: doi,
      dateOfIncorporation: doi,
      address: p.address || '',
      city: p.city || '',
      pincode: p.pincode || '',
      website: p.website || '',
      phone: p.phone || '',
      nature_of_business: nature,
      natureOfBusiness: nature,
      areas_of_practice: areas,
      areasOfPractice: areas,
    };

    if (logo) {
      out.company_logo = logo;
      out.companyLogo = logo;
    }

    // Password is write-only; omit when blank so edits do not clear Hub credentials.
    if (password.trim()) {
      out.password = password.trim();
    } else {
      delete out.password;
    }

    return out;
  }

  /**
   * Create a new partner / onboarding record in NB Hub.
   */
  async createPartner(payload: Partial<HubPartner> | CreateHubPartnerDto): Promise<HubPartner> {
    const normalized = this.normalizePartnerPayload(payload);
    const res = await this.request<HubPartner>('/admin/onboarding', {
      method: 'POST',
      body: JSON.stringify(normalized),
    });
    if (!res.data && res.user) return this.normalizePartnerResponse(res.user);
    if (!res.data) throw new Error(res.message || 'Failed to create partner in NB Hub');
    return this.normalizePartnerResponse(res.data);
  }

  /**
   * Update an existing partner in NB Hub.
   */
  async updatePartner(id: string, payload: Partial<HubPartner> | UpdateHubPartnerDto): Promise<HubPartner> {
    const normalized = this.normalizePartnerPayload(payload);
    const res = await this.request<HubPartner>(`/admin/onboarding/${encodeURIComponent(id)}`, {
      method: 'PUT',
      body: JSON.stringify(normalized),
    });
    if (!res.data && res.user) return this.normalizePartnerResponse(res.user);
    if (!res.data) throw new Error(res.message || 'Failed to update partner in NB Hub');
    return this.normalizePartnerResponse(res.data);
  }

  /**
   * Move a partner record to trash in NB Hub.
   */
  async deletePartner(id: string): Promise<boolean> {
    const res = await this.request<{ success: boolean; message?: string }>(
      `/admin/onboarding/${encodeURIComponent(id)}`,
      {
        method: 'DELETE',
      },
    );
    return res.success === true;
  }

  /**
   * Move multiple partner records to trash in NB Hub.
   */
  async bulkDeletePartners(ids: string[]): Promise<{ deleted: number; failed: number }> {
    const unique = [...new Set(ids.map((id) => String(id || '').trim()).filter(Boolean))];
    let deleted = 0;
    let failed = 0;
    const chunkSize = 10;
    for (let i = 0; i < unique.length; i += chunkSize) {
      const chunk = unique.slice(i, i + chunkSize);
      const results = await Promise.allSettled(chunk.map((id) => this.deletePartner(id)));
      for (const r of results) {
        if (r.status === 'fulfilled' && r.value) deleted++;
        else failed++;
      }
    }
    return { deleted, failed };
  }

  /**
   * Fetch all trash / archived records from NB Hub.
   */
  async getTrashRecords(): Promise<HubTrashRecord[]> {
    const res = await this.request<HubTrashRecord[]>('/admin/trash', {
      method: 'GET',
    });
    return res.data || [];
  }

  /**
   * Best-effort sync of CRM-selected Hub admins.
   * Returns null if Hub does not expose the endpoint yet (404).
   */
  async syncCrmAdmins(
    admins: Array<{
      id?: string;
      employeeCode: string;
      employee_code?: string;
      email: string;
      fullName?: string | null;
      username?: string | null;
      userId?: string | null;
      profiles?: string[] | null;
    }>,
  ): Promise<{ ok: boolean; skipped?: boolean; message?: string } | null> {
    const candidates = ['/admin/crm-admins', '/admin/admins', '/crm/admins'];
    const employeeCodes = admins.map((a) => a.employeeCode);
    let lastErr: Error | null = null;
    for (const endpoint of candidates) {
      try {
        await this.request(endpoint, {
          method: 'PUT',
          body: JSON.stringify({
            // Identity for Hub = employee_code (preserve leading zeros)
            admins: admins.map((a) => ({
              ...a,
              id: a.employeeCode,
              employeeCode: a.employeeCode,
              employee_code: a.employeeCode,
              profiles: Array.isArray(a.profiles) && a.profiles.length
                ? a.profiles
                : ['CP', 'CA', 'DSA', 'MEMBER'],
            })),
            employeeCodes,
            employee_codes: employeeCodes,
            emails: admins.map((a) => a.email),
            source: 'NB_CRM',
            idField: 'employeeCode',
          }),
        });
        return { ok: true };
      } catch (err: any) {
        const msg = String(err?.message || '');
        if (/404|not found|cannot\s+put/i.test(msg)) {
          lastErr = err;
          continue;
        }
        throw err;
      }
    }
    return {
      ok: false,
      skipped: true,
      message: lastErr?.message || 'Hub admin sync endpoint not available',
    };
  }

  /**
   * Enrich NB Hub partner list with HRMS assignment & New CP metadata.
   * Partners without an assigned/onboarded staff member (self-onboarded) are marked `is_new_cp: true`.
   */
  async enrichPartnersWithAssignments(partners: HubPartner[]): Promise<HubPartner[]> {
    let rows: any[] = [];
    try {
      rows = await (prisma as any).hubPartnerAssignment.findMany();
    } catch {
      rows = [];
    }

    const byHubId = new Map<string, any>();
    const byEmail = new Map<string, any>();
    const byPhone = new Map<string, any>();
    for (const r of rows) {
      if (r.hubPartnerId) byHubId.set(String(r.hubPartnerId), r);
      if (r.email) byEmail.set(String(r.email).trim().toLowerCase(), r);
      const p10 = last10Digits(r.phone);
      if (p10.length >= 10) byPhone.set(p10, r);
    }

    return partners.map((p) => {
      const emailKey = (p.email || '').trim().toLowerCase();
      const phoneKey = last10Digits(p.phone);
      const meta =
        (p.id ? byHubId.get(p.id) : null) ||
        (emailKey ? byEmail.get(emailKey) : null) ||
        (phoneKey.length >= 10 ? byPhone.get(phoneKey) : null);

      const assignedId =
        meta?.assignedToEmployeeId ?? p.assigned_to_employee_id ?? null;
      const assignedName =
        meta?.assignedToName ?? p.assigned_to_name ?? null;
      const dealsClosedById =
        meta?.dealsClosedByEmployeeId ?? (p as any).deals_closed_by_employee_id ?? (p as any).dealsClosedByEmployeeId ?? null;
      const dealsClosedByName =
        meta?.dealsClosedByName ?? (p as any).deals_closed_by_name ?? (p as any).dealsClosedByName ?? null;
      const onboardedId =
        meta?.onboardedByEmployeeId ?? p.onboarded_by_employee_id ?? null;
      const onboardedName =
        meta?.onboardedByName ?? p.onboarded_by_name ?? null;

      // Self-onboarded CP (no internal staff assigned or onboarded) => marked as New CP
      const isSelfOnboarded = assignedId == null && onboardedId == null;
      const isNewCp = meta ? Boolean(meta.isNewCp || isSelfOnboarded) : isSelfOnboarded;
      const rawRate = meta?.commissionRate ?? (p as any).commission_rate ?? (p as any).commissionRate ?? null;
      const commissionRate = rawRate != null && Number.isFinite(Number(rawRate)) ? Number(rawRate) : null;
      const commissionNotes = meta?.commissionNotes ?? (p as any).commission_notes ?? (p as any).commissionNotes ?? null;
      const isBlacklisted = Boolean(
        meta?.isBlacklisted ?? (p as any).is_blacklisted ?? (p as any).isBlacklisted ?? false,
      );
      const blacklistReason = meta?.blacklistReason ?? (p as any).blacklist_reason ?? (p as any).blacklistReason ?? null;
      const blacklistedAt = meta?.blacklistedAt ? new Date(meta.blacklistedAt).toISOString() : ((p as any).blacklisted_at ?? null);
      const blacklistedBy = meta?.blacklistedBy ?? (p as any).blacklisted_by ?? null;
      const rawStatus = String(p.status ?? 'ACTIVE').toUpperCase();
      const effectiveStatus = isBlacklisted ? 'BLACKLISTED' : rawStatus;

      return {
        ...p,
        status: effectiveStatus,
        is_blacklisted: isBlacklisted,
        isBlacklisted,
        blacklist_reason: blacklistReason,
        blacklistReason,
        blacklisted_at: blacklistedAt,
        blacklistedAt,
        blacklisted_by: blacklistedBy,
        blacklistedBy,
        assigned_to_employee_id: assignedId,
        assigned_to_name: assignedName,
        assignedToEmployeeId: assignedId,
        assignedToName: assignedName,
        deals_closed_by_employee_id: dealsClosedById,
        deals_closed_by_name: dealsClosedByName,
        dealsClosedByEmployeeId: dealsClosedById,
        dealsClosedByName: dealsClosedByName,
        onboarded_by_employee_id: onboardedId,
        onboarded_by_name: onboardedName,
        onboardedByEmployeeId: onboardedId,
        onboardedByName: onboardedName,
        is_new_cp: isNewCp,
        isNewCp,
        commission_rate: commissionRate,
        commissionRate,
        commission_notes: commissionNotes,
        commissionNotes,
      };
    });
  }

  async upsertPartnerAssignment(input: {
    hubPartnerId?: string | null;
    email?: string | null;
    phone?: string | null;
    companyOrFirmName?: string | null;
    contactPersonName?: string | null;
    assignedToEmployeeId?: number | null;
    assignedToName?: string | null;
    dealsClosedByEmployeeId?: number | null;
    dealsClosedByName?: string | null;
    onboardedByEmployeeId?: number | null;
    onboardedByName?: string | null;
    isNewCp?: boolean;
    commissionRate?: number | null;
    commissionNotes?: string | null;
    isBlacklisted?: boolean;
    blacklistReason?: string | null;
    blacklistedAt?: Date | null;
    blacklistedBy?: string | null;
  }) {
    const cleanPhone = last10Digits(input.phone);
    const cleanEmail = input.email?.trim().toLowerCase() || null;
    const hubId = input.hubPartnerId?.trim() || null;

    let existing: any = null;
    if (hubId) {
      existing = await (prisma as any).hubPartnerAssignment.findUnique({
        where: { hubPartnerId: hubId },
      });
    }
    if (!existing && (cleanEmail || cleanPhone.length >= 10)) {
      const orConds: any[] = [];
      if (cleanEmail) orConds.push({ email: { equals: cleanEmail, mode: 'insensitive' } });
      if (cleanPhone.length >= 10) orConds.push({ phone: { contains: cleanPhone } });
      if (orConds.length > 0) {
        existing = await (prisma as any).hubPartnerAssignment.findFirst({
          where: { OR: orConds },
        });
      }
    }

    const data: Record<string, any> = {};
    if (hubId) data.hubPartnerId = hubId;
    if (cleanEmail) data.email = cleanEmail;
    if (cleanPhone) data.phone = cleanPhone;
    if (input.companyOrFirmName !== undefined) data.companyOrFirmName = input.companyOrFirmName;
    if (input.contactPersonName !== undefined) data.contactPersonName = input.contactPersonName;
    if (input.assignedToEmployeeId !== undefined) data.assignedToEmployeeId = input.assignedToEmployeeId;
    if (input.assignedToName !== undefined) data.assignedToName = input.assignedToName;
    if (input.dealsClosedByEmployeeId !== undefined) data.dealsClosedByEmployeeId = input.dealsClosedByEmployeeId;
    if (input.dealsClosedByName !== undefined) data.dealsClosedByName = input.dealsClosedByName;
    if (input.onboardedByEmployeeId !== undefined) data.onboardedByEmployeeId = input.onboardedByEmployeeId;
    if (input.onboardedByName !== undefined) data.onboardedByName = input.onboardedByName;
    if (input.isNewCp !== undefined) data.isNewCp = input.isNewCp;
    if (input.commissionRate !== undefined) {
      data.commissionRate =
        input.commissionRate != null && Number.isFinite(Number(input.commissionRate))
          ? Number(input.commissionRate)
          : null;
    }
    if (input.commissionNotes !== undefined) {
      data.commissionNotes = input.commissionNotes?.trim() || null;
    }
    if (input.isBlacklisted !== undefined) data.isBlacklisted = input.isBlacklisted;
    if (input.blacklistReason !== undefined) data.blacklistReason = input.blacklistReason?.trim() || null;
    if (input.blacklistedAt !== undefined) data.blacklistedAt = input.blacklistedAt;
    if (input.blacklistedBy !== undefined) data.blacklistedBy = input.blacklistedBy?.trim() || null;

    if (existing) {
      return (prisma as any).hubPartnerAssignment.update({
        where: { id: existing.id },
        data,
      });
    }

    return (prisma as any).hubPartnerAssignment.create({ data });
  }

  async listAllPartnersEnriched(): Promise<HubPartner[]> {
    const cached = await this._redisGetJson<HubPartner[]>(HubApiService.REDIS_PARTNERS_KEY);
    if (cached && Array.isArray(cached) && cached.length > 0) {
      return cached;
    }
    try {
      const all = await this.getAllPartners();
      const enriched = await this.enrichPartnersWithAssignments(all);
      await this._redisSetJson(HubApiService.REDIS_PARTNERS_KEY, enriched, 60);
      return enriched;
    } catch {
      const rows = await (prisma as any).hubPartnerAssignment.findMany({
        orderBy: { updatedAt: 'desc' },
      });
      return rows.map((r: any) =>
        this.normalizePartnerResponse({
          id: r.hubPartnerId || r.id,
          role: 'CP',
          email: r.email || '',
          username: r.email || r.phone || r.id,
          phone: r.phone,
          company_or_firm_name: r.companyOrFirmName,
          contact_person_name: r.contactPersonName,
          assigned_to_employee_id: r.assignedToEmployeeId,
          assigned_to_name: r.assignedToName,
          onboarded_by_employee_id: r.onboardedByEmployeeId,
          onboarded_by_name: r.onboardedByName,
          is_new_cp: r.isNewCp,
          is_blacklisted: r.isBlacklisted,
          blacklist_reason: r.blacklistReason,
          blacklisted_at: r.blacklistedAt ? new Date(r.blacklistedAt).toISOString() : null,
          blacklisted_by: r.blacklistedBy,
          status: r.isBlacklisted ? 'BLACKLISTED' : 'ACTIVE',
        }),
      );
    }
  }

  /**
   * List enriched Channel Partners for Visitor Desk dropdown & lookup.
   * Excludes blacklisted and non-ACTIVE partners.
   */
  async listChannelPartners(): Promise<HubPartner[]> {
    const enriched = await this.listAllPartnersEnriched();
    return enriched.filter(
      (p) =>
        !(p as any).isBlacklisted &&
        (p.status || 'ACTIVE').toUpperCase() === 'ACTIVE',
    );
  }

  async getCpTierConfig() {
    const defaults = {
      bronzeMinDeals: 1,
      silverMinDeals: 3,
      goldMinDeals: 5,
      bronzeLabel: 'Bronze',
      silverLabel: 'Silver',
      goldLabel: 'Gold',
      bronzeColor: '#CD7F32',
      silverColor: '#94A3B8',
      goldColor: '#D4AF37',
    };
    try {
      const row = await prisma.crmSetting.findUnique({
        where: { key: 'nb_hub_cp_tier_config' },
      });
      if (!row?.value) return defaults;
      const parsed = JSON.parse(row.value);
      const b = Number(parsed?.bronzeMinDeals);
      const s = Number(parsed?.silverMinDeals);
      const g = Number(parsed?.goldMinDeals);
      return {
        bronzeMinDeals: Number.isFinite(b) && b >= 0 ? Math.round(b) : defaults.bronzeMinDeals,
        silverMinDeals: Number.isFinite(s) && s >= 1 ? Math.round(s) : defaults.silverMinDeals,
        goldMinDeals: Number.isFinite(g) && g >= 1 ? Math.round(g) : defaults.goldMinDeals,
        bronzeLabel: String(parsed?.bronzeLabel || defaults.bronzeLabel).trim() || defaults.bronzeLabel,
        silverLabel: String(parsed?.silverLabel || defaults.silverLabel).trim() || defaults.silverLabel,
        goldLabel: String(parsed?.goldLabel || defaults.goldLabel).trim() || defaults.goldLabel,
        bronzeColor: String(parsed?.bronzeColor || defaults.bronzeColor).trim() || defaults.bronzeColor,
        silverColor: String(parsed?.silverColor || defaults.silverColor).trim() || defaults.silverColor,
        goldColor: String(parsed?.goldColor || defaults.goldColor).trim() || defaults.goldColor,
      };
    } catch {
      return defaults;
    }
  }

  async setCpTierConfig(input: {
    bronzeMinDeals: number;
    silverMinDeals: number;
    goldMinDeals: number;
    bronzeLabel?: string;
    silverLabel?: string;
    goldLabel?: string;
    bronzeColor?: string;
    silverColor?: string;
    goldColor?: string;
    updatedBy?: string | null;
  }) {
    const b = Math.max(0, Math.round(Number(input.bronzeMinDeals)));
    const s = Math.max(b + 1, Math.round(Number(input.silverMinDeals)));
    const g = Math.max(s + 1, Math.round(Number(input.goldMinDeals)));
    const next = {
      bronzeMinDeals: b,
      silverMinDeals: s,
      goldMinDeals: g,
      bronzeLabel: (input.bronzeLabel || 'Bronze').trim(),
      silverLabel: (input.silverLabel || 'Silver').trim(),
      goldLabel: (input.goldLabel || 'Gold').trim(),
      bronzeColor: (input.bronzeColor || '#CD7F32').trim(),
      silverColor: (input.silverColor || '#94A3B8').trim(),
      goldColor: (input.goldColor || '#D4AF37').trim(),
    };
    await prisma.crmSetting.upsert({
      where: { key: 'nb_hub_cp_tier_config' },
      update: { value: JSON.stringify(next), updatedBy: input.updatedBy ?? null },
      create: {
        key: 'nb_hub_cp_tier_config',
        value: JSON.stringify(next),
        description: 'Configurable Bronze / Silver / Gold CP tier thresholds and colors for NB Hub',
        updatedBy: input.updatedBy ?? null,
      },
    });
    return next;
  }

  async getWelcomePopupConfig() {
    const validFreq = new Set(['EVERY_LOGIN', 'ONCE_PER_SESSION', 'ONCE_PER_DAY', 'ONCE_EVER']);
    const validTheme = new Set(['LUXURY_DARK', 'CLEAN_LIGHT', 'BRAND_GOLD']);
    const validDisplayMode = new Set(['RANDOM', 'ALL', 'FIRST']);
    const normalizeItems = (rawList: any[]) =>
      rawList
        .filter((it: any) => it && typeof it.url === 'string' && it.url.trim().length > 0)
        .map((it: any, idx: number) => ({
          id: String(it.id || `item_${idx + 1}`),
          type: (String(it.type || 'image').toLowerCase() === 'video' ? 'video' : 'image') as 'image' | 'video',
          url: String(it.url).trim(),
          title: it.title ? String(it.title).trim() : '',
          caption: it.caption ? String(it.caption).trim() : '',
          imageSkipSeconds: Math.max(0, Math.min(120, Math.round(Number(it.imageSkipSeconds ?? 5) || 0))),
          videoRequireHalfWatch: it.videoRequireHalfWatch !== false,
          sortOrder: Number.isFinite(Number(it.sortOrder)) ? Number(it.sortOrder) : idx,
        }))
        .sort((a: any, b: any) => a.sortOrder - b.sortOrder);

    const normalizePopup = (raw: any, idx: number) => {
      const freq = String(raw?.showFrequency || 'ONCE_PER_SESSION').toUpperCase();
      const theme = String(raw?.themeStyle || 'LUXURY_DARK').toUpperCase();
      const roles = Array.isArray(raw?.targetRoles)
        ? raw.targetRoles.map((r: unknown) => String(r || '').trim().toUpperCase()).filter(Boolean)
        : ['CP', 'CA', 'DSA', 'MEMBER'];
      return {
        id: String(raw?.id || `popup_${idx + 1}`),
        enabled: raw?.enabled !== false,
        title: String(raw?.title ?? 'Welcome to NB Hub').trim() || 'Welcome to NB Hub',
        subtitle: String(raw?.subtitle ?? '').trim(),
        ctaLabel: String(raw?.ctaLabel ?? 'Get Started').trim() || 'Get Started',
        ctaUrl: String(raw?.ctaUrl ?? '').trim(),
        skipLabel: String(raw?.skipLabel ?? 'Skip').trim() || 'Skip',
        showFrequency: validFreq.has(freq) ? freq : 'ONCE_PER_SESSION',
        targetRoles: roles.length > 0 ? roles : ['CP', 'CA', 'DSA', 'MEMBER'],
        backdropDismissible: raw?.backdropDismissible === true,
        autoAdvanceImages: raw?.autoAdvanceImages === true,
        themeStyle: validTheme.has(theme) ? theme : 'LUXURY_DARK',
        accentColor: /^#[0-9A-Fa-f]{6}$/.test(String(raw?.accentColor || ''))
          ? String(raw.accentColor)
          : '#D4AF37',
        sortOrder: Number.isFinite(Number(raw?.sortOrder)) ? Number(raw.sortOrder) : idx,
        items: normalizeItems(Array.isArray(raw?.items) ? raw.items : []),
      };
    };

    const defaultPopup = normalizePopup(
      {
        id: 'popup_1',
        enabled: true,
        title: 'Welcome to NB Hub',
        subtitle: 'Explore partner updates, offers & resources',
        ctaLabel: 'Get Started',
        skipLabel: 'Skip',
        showFrequency: 'ONCE_PER_SESSION',
        targetRoles: ['CP', 'CA', 'DSA', 'MEMBER'],
        themeStyle: 'LUXURY_DARK',
        accentColor: '#D4AF37',
        items: [],
      },
      0,
    );

    const defaults = {
      enabled: false,
      displayMode: 'ALL' as 'RANDOM' | 'ALL' | 'FIRST',
      title: defaultPopup.title,
      subtitle: defaultPopup.subtitle,
      ctaLabel: defaultPopup.ctaLabel,
      ctaUrl: defaultPopup.ctaUrl,
      skipLabel: defaultPopup.skipLabel,
      showFrequency: defaultPopup.showFrequency,
      targetRoles: defaultPopup.targetRoles,
      backdropDismissible: false,
      autoAdvanceImages: false,
      themeStyle: defaultPopup.themeStyle,
      accentColor: defaultPopup.accentColor,
      version: 1,
      updatedAt: null as string | null,
      updatedBy: null as string | null,
      items: defaultPopup.items,
      popups: [defaultPopup],
    };

    try {
      const row = await prisma.crmSetting.findUnique({
        where: { key: 'nb_hub_welcome_popup_config' },
      });
      if (!row?.value) return defaults;
      const parsed = JSON.parse(row.value);
      const rawPopups = Array.isArray(parsed?.popups) ? parsed.popups : null;
      const popups =
        rawPopups && rawPopups.length > 0
          ? rawPopups.map((p: any, idx: number) => normalizePopup(p, idx)).sort((a: any, b: any) => a.sortOrder - b.sortOrder)
          : [normalizePopup(parsed, 0)];
      const first = popups[0] || defaultPopup;
      const dm = String(parsed?.displayMode || 'ALL').toUpperCase();

      return {
        enabled: parsed?.enabled === true,
        displayMode: (validDisplayMode.has(dm) ? dm : 'ALL') as 'RANDOM' | 'ALL' | 'FIRST',
        title: first.title,
        subtitle: first.subtitle,
        ctaLabel: first.ctaLabel,
        ctaUrl: first.ctaUrl,
        skipLabel: first.skipLabel,
        showFrequency: first.showFrequency,
        targetRoles: first.targetRoles,
        backdropDismissible: first.backdropDismissible,
        autoAdvanceImages: first.autoAdvanceImages,
        themeStyle: first.themeStyle,
        accentColor: first.accentColor,
        version: Number(parsed?.version) || 1,
        updatedAt: parsed?.updatedAt ? String(parsed.updatedAt) : null,
        updatedBy: parsed?.updatedBy ? String(parsed.updatedBy) : null,
        items: first.items,
        popups,
      };
    } catch {
      return defaults;
    }
  }

  async setWelcomePopupConfig(input: any, updatedBy?: string | null) {
    const prev = await this.getWelcomePopupConfig();
    const validFreq = new Set(['EVERY_LOGIN', 'ONCE_PER_SESSION', 'ONCE_PER_DAY', 'ONCE_EVER']);
    const validTheme = new Set(['LUXURY_DARK', 'CLEAN_LIGHT', 'BRAND_GOLD']);
    const validDisplayMode = new Set(['RANDOM', 'ALL', 'FIRST']);
    const normalizeItems = (rawList: any[]) =>
      rawList
        .filter((it: any) => it && typeof it.url === 'string' && it.url.trim().length > 0)
        .map((it: any, idx: number) => ({
          id: String(it.id || `item_${Date.now()}_${idx + 1}`),
          type: (String(it.type || 'image').toLowerCase() === 'video' ? 'video' : 'image') as 'image' | 'video',
          url: String(it.url).trim(),
          title: it.title ? String(it.title).trim() : '',
          caption: it.caption ? String(it.caption).trim() : '',
          imageSkipSeconds: Math.max(0, Math.min(120, Math.round(Number(it.imageSkipSeconds ?? 5) || 0))),
          videoRequireHalfWatch: it.videoRequireHalfWatch !== false,
          sortOrder: idx,
        }));

    const normalizePopup = (raw: any, idx: number) => {
      const freq = String(raw?.showFrequency || prev.showFrequency).toUpperCase();
      const theme = String(raw?.themeStyle || prev.themeStyle).toUpperCase();
      const roles = Array.isArray(raw?.targetRoles)
        ? raw.targetRoles.map((r: unknown) => String(r || '').trim().toUpperCase()).filter(Boolean)
        : prev.targetRoles;
      return {
        id: String(raw?.id || `popup_${Date.now()}_${idx + 1}`),
        enabled: raw?.enabled !== false,
        title: String(raw?.title ?? prev.title).trim() || 'Welcome to NB Hub',
        subtitle: String(raw?.subtitle ?? '').trim(),
        ctaLabel: String(raw?.ctaLabel ?? prev.ctaLabel).trim() || 'Get Started',
        ctaUrl: String(raw?.ctaUrl ?? '').trim(),
        skipLabel: String(raw?.skipLabel ?? prev.skipLabel).trim() || 'Skip',
        showFrequency: validFreq.has(freq) ? freq : 'ONCE_PER_SESSION',
        targetRoles: roles.length > 0 ? roles : ['CP', 'CA', 'DSA', 'MEMBER'],
        backdropDismissible: Boolean(raw?.backdropDismissible),
        autoAdvanceImages: Boolean(raw?.autoAdvanceImages),
        themeStyle: validTheme.has(theme) ? theme : 'LUXURY_DARK',
        accentColor: /^#[0-9A-Fa-f]{6}$/.test(String(raw?.accentColor || ''))
          ? String(raw.accentColor)
          : prev.accentColor,
        sortOrder: idx,
        items: normalizeItems(Array.isArray(raw?.items) ? raw.items : []),
      };
    };

    const rawPopups = Array.isArray(input?.popups) ? input.popups : null;
    const popups =
      rawPopups && rawPopups.length > 0
        ? rawPopups.map((p: any, idx: number) => normalizePopup(p, idx))
        : [normalizePopup(input, 0)];
    const first = popups[0];
    const dm = String(input?.displayMode || prev.displayMode || 'ALL').toUpperCase();

    const next = {
      enabled: Boolean(input?.enabled),
      displayMode: validDisplayMode.has(dm) ? dm : 'ALL',
      title: first.title,
      subtitle: first.subtitle,
      ctaLabel: first.ctaLabel,
      ctaUrl: first.ctaUrl,
      skipLabel: first.skipLabel,
      showFrequency: first.showFrequency,
      targetRoles: first.targetRoles,
      backdropDismissible: first.backdropDismissible,
      autoAdvanceImages: first.autoAdvanceImages,
      themeStyle: first.themeStyle,
      accentColor: first.accentColor,
      version: (Number(prev.version) || 1) + 1,
      updatedAt: new Date().toISOString(),
      updatedBy: updatedBy || 'NB Hub Admin',
      items: first.items,
      popups,
    };

    await prisma.crmSetting.upsert({
      where: { key: 'nb_hub_welcome_popup_config' },
      update: { value: JSON.stringify(next), updatedBy: next.updatedBy },
      create: {
        key: 'nb_hub_welcome_popup_config',
        value: JSON.stringify(next),
        description: 'Configurable Welcome Popup (multi-popup, images, videos, skip timers, target roles) for NB Hub',
        updatedBy: next.updatedBy,
      },
    });
    return next;
  }

  async getHubVersionPolicy() {
    const defaults = {
      minVersion: '1.0.0',
      maxVersion: '1.0.0',
      updateUrlWeb: 'https://hub.nbsince1946.com',
      updateUrlAndroid: '',
      updateUrlIos: '',
      updatedAt: null as string | null,
      updatedBy: null as string | null,
    };
    try {
      const row = await prisma.crmSetting.findUnique({
        where: { key: 'nb_hub_version_policy' },
      });
      if (!row?.value) return defaults;
      const parsed = JSON.parse(row.value);
      return {
        minVersion: String(parsed?.minVersion || defaults.minVersion).trim(),
        maxVersion: String(parsed?.maxVersion || defaults.maxVersion).trim(),
        updateUrlWeb: String(parsed?.updateUrlWeb ?? defaults.updateUrlWeb).trim(),
        updateUrlAndroid: String(parsed?.updateUrlAndroid ?? '').trim(),
        updateUrlIos: String(parsed?.updateUrlIos ?? '').trim(),
        updatedAt: parsed?.updatedAt ? String(parsed.updatedAt) : null,
        updatedBy: parsed?.updatedBy ? String(parsed.updatedBy) : null,
      };
    } catch {
      return defaults;
    }
  }

  async setHubVersionPolicy(input: {
    minVersion?: string;
    maxVersion?: string;
    updateUrlWeb?: string;
    updateUrlAndroid?: string;
    updateUrlIos?: string;
    updatedBy?: string | null;
  }) {
    const prev = await this.getHubVersionPolicy();
    const next = {
      minVersion: String(input.minVersion ?? prev.minVersion).trim() || '1.0.0',
      maxVersion: String(input.maxVersion ?? prev.maxVersion).trim() || '1.0.0',
      updateUrlWeb: String(input.updateUrlWeb ?? prev.updateUrlWeb).trim(),
      updateUrlAndroid: String(input.updateUrlAndroid ?? prev.updateUrlAndroid).trim(),
      updateUrlIos: String(input.updateUrlIos ?? prev.updateUrlIos).trim(),
      updatedAt: new Date().toISOString(),
      updatedBy: input.updatedBy ?? 'Superadmin',
    };
    await prisma.crmSetting.upsert({
      where: { key: 'nb_hub_version_policy' },
      update: { value: JSON.stringify(next), updatedBy: next.updatedBy },
      create: {
        key: 'nb_hub_version_policy',
        value: JSON.stringify(next),
        description: 'NB Hub App version policy controlled by CRM Superadmin',
        updatedBy: next.updatedBy,
      },
    });
    return next;
  }

  async setPartnerBlacklist(
    partnerId: string,
    opts: {
      isBlacklisted: boolean;
      reason?: string | null;
      actorName?: string | null;
      email?: string | null;
      phone?: string | null;
    },
  ) {
    const nextStatus = opts.isBlacklisted ? 'BLACKLISTED' : 'ACTIVE';
    await this.updatePartner(partnerId, { status: nextStatus }).catch(() => {});
    return this.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      email: opts.email ?? undefined,
      phone: opts.phone ?? undefined,
      isBlacklisted: opts.isBlacklisted,
      blacklistReason: opts.isBlacklisted ? (opts.reason?.trim() || 'Blacklisted by Admin') : null,
      blacklistedAt: opts.isBlacklisted ? new Date() : null,
      blacklistedBy: opts.isBlacklisted ? (opts.actorName?.trim() || 'NB Hub Admin') : null,
    });
  }

  /**
   * Find an existing Channel Partner by 10-digit phone number.
   */
  async lookupChannelPartnerByPhone(phone: string): Promise<HubPartner | null> {
    const p10 = last10Digits(phone);
    if (p10.length < 10) return null;
    const partners = await this.listChannelPartners();
    return partners.find((p) => last10Digits(p.phone) === p10) ?? null;
  }

  /**
   * Build full NB Hub hierarchy: CP -> CP Clients (CrmLead) -> Status, Follow-ups, Visits, Updates & Transfer History.
   * When `identifier` or `partnerId` is provided, scopes strictly to that CP's own data.
   */
  async getPartnersHierarchy(options?: {
    partnerId?: string;
    identifier?: string;
    search?: string;
    scope?: string;
    includeAllStatuses?: boolean;
  }) {
    const isUnfilteredAdmin =
      !options?.partnerId &&
      !options?.identifier &&
      !options?.search?.trim() &&
      !options?.scope &&
      options?.includeAllStatuses !== false;

    if (isUnfilteredAdmin) {
      const cached = await this._redisGetJson<any[]>(HubApiService.REDIS_HIERARCHY_KEY);
      if (cached && Array.isArray(cached)) {
        return cached;
      }
    }

    let partners =
      options?.includeAllStatuses === false
        ? await this.listChannelPartners()
        : await this.listAllPartnersEnriched();

    if (options?.partnerId) {
      const pid = options.partnerId.trim();
      partners = partners.filter((p) => p.id === pid);
    } else if (options?.identifier) {
      const ident = options.identifier.trim().toLowerCase();
      const ident10 = last10Digits(ident);
      partners = partners.filter((p) => {
        const emailMatch = (p.email || '').trim().toLowerCase() === ident;
        const userMatch = (p.username || '').trim().toLowerCase() === ident;
        const phoneMatch = ident10.length >= 10 && last10Digits(p.phone) === ident10;
        const idMatch = p.id.toLowerCase() === ident;
        return emailMatch || userMatch || phoneMatch || idMatch;
      });
    }

    if (options?.search && options.search.trim()) {
      const q = options.search.trim().toLowerCase();
      partners = partners.filter((p) => {
        return (
          (p.company_or_firm_name || '').toLowerCase().includes(q) ||
          (p.contact_person_name || '').toLowerCase().includes(q) ||
          (p.email || '').toLowerCase().includes(q) ||
          (p.phone || '').toLowerCase().includes(q) ||
          (p.assigned_to_name || '').toLowerCase().includes(q)
        );
      });
    }

    const leadWhere: any = {
      isDeleted: false,
      status: { notIn: ['NOT_INTERESTED', 'REJECTED'] },
      campaignId: { not: null },
      OR: [
        { hubPartnerId: { not: null } },
        { channelPartnerName: { not: null } },
        { leadSource: { contains: 'channel', mode: 'insensitive' } },
        { cpTransfers: { some: {} } },
      ],
    };
    if (options?.scope) {
      leadWhere.scope = options.scope;
    }

    const [leads, cpVisits, dealCommissions, tierConfig] = await Promise.all([
      prisma.crmLead.findMany({
        where: leadWhere,
        include: {
          assignedTo: { include: { generalInfo: { select: { fullName: true, designation: true } } } },
          telecaller: { include: { generalInfo: { select: { fullName: true, designation: true } } } },
          campaign: { select: { name: true, project: { select: { name: true } } } },
          followUps: {
            include: {
              assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
            },
            orderBy: [{ scheduledDate: 'desc' }, { createdAt: 'desc' }],
          },
          cpTransfers: {
            orderBy: { transferredAt: 'desc' },
          },
          loanApplication: {
            select: {
              loanType: true,
              loanStage: true,
              isDisbursed: true,
              disbursedAmount: true,
            },
          },
        },
        orderBy: { updatedAt: 'desc' },
      }),
      (prisma as any).visitorLog.findMany({
        where: {
          visitorType: {
            in: ['CHANNEL_PARTNER', 'CP', 'CA', 'DSA', 'CP_CUSTOMER', 'CA_CUSTOMER', 'DSA_CUSTOMER'],
          },
        },
        select: { id: true, hubPartnerId: true, referredByCpId: true, phoneNumber: true, checkInTime: true, status: true },
        orderBy: { checkInTime: 'desc' },
      }).catch(() => []),
      (prisma as any).dealCommission.findMany({
        where: { beneficiaryType: 'PARTNER' },
        orderBy: { createdAt: 'desc' },
      }).catch(() => []),
      this.getCpTierConfig(),
    ]);

    const commissionByLeadId = new Map<string, any>();
    for (const dc of dealCommissions as any[]) {
      if (dc.leadId && !commissionByLeadId.has(dc.leadId)) {
        commissionByLeadId.set(dc.leadId, dc);
      }
    }

    const normText = (v?: string | null) =>
      String(v || '').trim().toLowerCase().replace(/\s+/g, ' ');

    const matchesPartnerNameOrPhone = (p: HubPartner, name?: string | null, phone?: string | null) => {
      const p10 = last10Digits(p.phone);
      const l10 = last10Digits(phone);
      if (p10.length >= 10 && l10.length >= 10 && p10 === l10) return true;
      const n = normText(name);
      if (!n) return false;
      const firm = normText(p.company_or_firm_name);
      const contact = normText(p.contact_person_name);
      const uname = normText(p.username);
      return (
        (firm.length > 0 && n === firm) ||
        (contact.length > 0 && n === contact) ||
        (uname.length > 0 && n === uname)
      );
    };

    const serializeLead = (lead: any, relationType: 'CURRENT' | 'TRANSFERRED_OUT') => {
      const cf = (lead.customFields as Record<string, any>) || {};
      const events = Array.isArray(cf.events) ? cf.events.slice(-15).reverse() : [];
      const siteVisits = Array.isArray(cf.siteVisits) ? cf.siteVisits : [];
      const visitCount =
        typeof cf.siteVisitCount === 'number'
          ? cf.siteVisitCount
          : siteVisits.length > 0
            ? siteVisits.length
            : lead.visitedAt
              ? 1
              : 0;

      const dc = commissionByLeadId.get(lead.id);
      const isDealWon =
        lead.status === 'WON' ||
        lead.status === 'BOOKING_CONFIRMED' ||
        Boolean(dc);
      const dealDateRaw = dc?.createdAt || lead.updatedAt || lead.createdAt;
      const dealDate = dealDateRaw ? new Date(dealDateRaw) : null;
      const dealYear = dealDate ? dealDate.getUTCFullYear() : null;
      const dealAmount = dc ? Number(dc.dealAmount || 0) : Number(cf.dealAmount || 0);
      const commissionRate = dc ? Number(dc.commissionRate || 0) : null;
      const commissionAmount = dc ? Number(dc.commissionAmount || 0) : 0;

      const cpHistoryArr = Array.isArray(cf.cpHistory) ? cf.cpHistory : [];
      const isCpTransferred = Boolean(cf.isCpTransferred || cpHistoryArr.length > 0);
      return {
        id: lead.id,
        name: lead.name || 'Unnamed Client',
        phone: lead.phone,
        scope: lead.scope,
        status: lead.status,
        leadSource: lead.leadSource,
        isCpTransferred,
        isTransferredLead: isCpTransferred,
        cpTransferCount: cpHistoryArr.length,
        cpHistory: cpHistoryArr,
        projectName: lead.campaign?.project?.name || cf.projectName || null,
        campaignName: lead.campaign?.name || null,
        unitNo: cf.unitNo || cf.unitNumber || null,
        channelPartnerName: lead.channelPartnerName,
        hubPartnerId: lead.hubPartnerId,
        relationType,
        ownership: relationType,
        assignedToName: lead.assignedTo?.generalInfo?.fullName || null,
        currentlyHandledById: cf.currentlyHandledById ?? null,
        currentlyHandledByName: cf.currentlyHandledByName || null,
        partnerRole: cf.partnerRole || lead.referenceType || null,
        telecallerName: lead.telecaller?.generalInfo?.fullName || null,
        siteVisitCount: visitCount,
        visitedAt: lead.visitedAt ? new Date(lead.visitedAt).toISOString() : null,
        scheduledVisitAt: lead.scheduledVisitAt ? new Date(lead.scheduledVisitAt).toISOString() : null,
        lastCallAt: lead.lastCallAt ? new Date(lead.lastCallAt).toISOString() : null,
        createdAt: new Date(lead.createdAt).toISOString(),
        updatedAt: new Date(lead.updatedAt).toISOString(),
        isDealWon,
        dealAmount,
        commissionRate,
        commissionAmount,
        commissionStatus: dc?.status || null,
        dealDate: dealDate ? dealDate.toISOString() : null,
        dealYear,
        approvedAt: dc?.approvedAt ? new Date(dc.approvedAt).toISOString() : null,
        dealRemarks: dc?.remarks || null,
        loanType: lead.loanApplication?.loanType || null,
        loanStage: lead.loanApplication?.loanStage || null,
        isDisbursed: lead.loanApplication?.isDisbursed === true,
        disbursedAmount: lead.loanApplication?.disbursedAmount || null,
        followUps: (lead.followUps || []).map((f: any) => ({
          id: f.id,
          scheduledDate: new Date(f.scheduledDate).toISOString(),
          scheduledTime: f.scheduledTime,
          status: f.status,
          remarks: f.remarks,
          assignedToName: f.assignedTo?.generalInfo?.fullName || null,
          createdAt: new Date(f.createdAt).toISOString(),
        })),
        updates: events,
        cpTransferHistory: (lead.cpTransfers || []).map((t: any) => ({
          id: t.id,
          fromCpId: t.fromCpId,
          fromCpName: t.fromCpName,
          toCpId: t.toCpId,
          toCpName: t.toCpName,
          transferredByName: t.transferredByName,
          source: t.source,
          remarks: t.remarks,
          transferredAt: new Date(t.transferredAt).toISOString(),
        })),
        isTransferred:
          (lead.cpTransfers || []).length > 0 ||
          (Array.isArray(cf.cpHistory) && cf.cpHistory.length > 0),
        transferCount: (lead.cpTransfers || []).length,
        lastTransferredAt: lead.cpTransfers?.[0]?.transferredAt
          ? new Date(lead.cpTransfers[0].transferredAt).toISOString()
          : null,
        transferredFromCpName: lead.cpTransfers?.[0]?.fromCpName || null,
        isDuplicate: cf.isDuplicate === true,
        duplicateOfLeadId: cf.duplicateOfLeadId || null,
        duplicateOfLeadName: cf.duplicateOfLeadName || null,
        duplicateReason: cf.duplicateReason || null,
      };
    };

    const result = partners.map((partner) => {
      const currentClients: any[] = [];
      const transferredOutClients: any[] = [];

      for (const lead of leads) {
        const cf = (lead.customFields as Record<string, any>) || {};
        const isCurrentOwner =
          (lead.hubPartnerId && lead.hubPartnerId === partner.id) ||
          (!lead.hubPartnerId &&
            matchesPartnerNameOrPhone(
              partner,
              lead.channelPartnerName,
              cf.channelPartnerPhone,
            ));

        if (isCurrentOwner) {
          currentClients.push(serializeLead(lead, 'CURRENT'));
        } else {
          const hadPriorOwnership = (lead.cpTransfers || []).some(
            (t: any) =>
              t.fromCpId === partner.id ||
              matchesPartnerNameOrPhone(partner, t.fromCpName, null),
          );
          if (hadPriorOwnership) {
            transferredOutClients.push(serializeLead(lead, 'TRANSFERRED_OUT'));
          }
        }
      }

      const partnerDeskVisits = cpVisits.filter(
        (v: any) =>
          (v.hubPartnerId && v.hubPartnerId === partner.id) ||
          (v.referredByCpId && v.referredByCpId === partner.id) ||
          (last10Digits(partner.phone).length >= 10 &&
            last10Digits(v.phoneNumber) === last10Digits(partner.phone)),
      );

      const allClients = [...currentClients, ...transferredOutClients];
      const pendingFollowUps = currentClients.reduce(
        (sum, c) =>
          sum + (c.followUps as any[]).filter((f) => f.status === 'PENDING').length,
        0,
      );
      const siteVisitsDone = currentClients.filter(
        (c) => c.siteVisitCount > 0 || c.status === 'SITE_VISIT_DONE',
      ).length;

      // 3-Monthly Average of Visits Done (rolling 90 days / 3 months)
      const ninetyDaysAgoMs = Date.now() - 90 * 24 * 60 * 60 * 1000;
      let visitsLast3Months = 0;
      for (const lead of leads) {
        const cf = (lead.customFields as Record<string, any>) || {};
        const isCurrentOwner =
          (lead.hubPartnerId && lead.hubPartnerId === partner.id) ||
          (!lead.hubPartnerId &&
            matchesPartnerNameOrPhone(
              partner,
              lead.channelPartnerName,
              cf.channelPartnerPhone,
            ));
        if (!isCurrentOwner) continue;

        const siteVisitsArr = Array.isArray(cf.siteVisits) ? cf.siteVisits : [];
        if (siteVisitsArr.length > 0) {
          for (const sv of siteVisitsArr) {
            const rawDt = sv?.visitedAt || sv?.date || sv?.createdAt || sv?.checkedInAt || lead.visitedAt || lead.updatedAt;
            const ts = rawDt ? new Date(rawDt).getTime() : NaN;
            if (Number.isFinite(ts) && ts >= ninetyDaysAgoMs) {
              visitsLast3Months += 1;
            }
          }
        } else {
          const visitCount =
            typeof cf.siteVisitCount === 'number'
              ? cf.siteVisitCount
              : lead.visitedAt || lead.status === 'SITE_VISIT_DONE'
                ? 1
                : 0;
          if (visitCount > 0) {
            const rawDt = lead.visitedAt || lead.updatedAt || lead.createdAt;
            const ts = rawDt ? new Date(rawDt).getTime() : NaN;
            if (Number.isFinite(ts) && ts >= ninetyDaysAgoMs) {
              visitsLast3Months += Math.max(1, visitCount);
            }
          }
        }
      }
      const threeMonthVisitAvg = Number((visitsLast3Months / 3).toFixed(2));
      const wonClients = currentClients.filter((c) => c.status === 'WON' || c.isDealWon === true).length;
      const partnerDeals = currentClients
        .filter((c) => c.isDealWon === true)
        .map((c) => ({
          leadId: c.id,
          leadName: c.name,
          leadPhone: c.phone,
          projectName: c.projectName,
          campaignName: c.campaignName,
          unitNo: c.unitNo,
          dealAmount: Number(c.dealAmount || 0),
          commissionRate: c.commissionRate,
          commissionAmount: Number(c.commissionAmount || 0),
          commissionStatus: c.commissionStatus || 'PENDING',
          dealDate: c.dealDate,
          dealYear: c.dealYear,
          approvedAt: c.approvedAt,
          remarks: c.dealRemarks,
          assignedToName: c.assignedToName,
        }));

      const dealsByYear: Record<string, number> = {};
      let totalDealAmount = 0;
      let totalCommissionAmount = 0;
      for (const d of partnerDeals) {
        if (d.dealYear != null) {
          const yKey = String(d.dealYear);
          dealsByYear[yKey] = (dealsByYear[yKey] || 0) + 1;
        }
        totalDealAmount += Number(d.dealAmount || 0);
        totalCommissionAmount += Number(d.commissionAmount || 0);
      }

      const dealsCount = partnerDeals.length;
      let tier: 'GOLD' | 'SILVER' | 'BRONZE' | 'NONE' = 'NONE';
      let tierLabel = 'Standard';
      let tierColor = '#64748B';
      if (threeMonthVisitAvg >= tierConfig.goldMinDeals) {
        tier = 'GOLD';
        tierLabel = tierConfig.goldLabel;
        tierColor = tierConfig.goldColor;
      } else if (threeMonthVisitAvg >= tierConfig.silverMinDeals) {
        tier = 'SILVER';
        tierLabel = tierConfig.silverLabel;
        tierColor = tierConfig.silverColor;
      } else if (threeMonthVisitAvg >= tierConfig.bronzeMinDeals) {
        tier = 'BRONZE';
        tierLabel = tierConfig.bronzeLabel;
        tierColor = tierConfig.bronzeColor;
      }

      const normalizedPartner = this.normalizePartnerResponse(partner);
      return {
        partner: {
          ...normalizedPartner,
          status: (partner as any).isBlacklisted
            ? 'BLACKLISTED'
            : String(partner.status || normalizedPartner.status || 'ACTIVE').toUpperCase(),
          isBlacklisted: Boolean((partner as any).isBlacklisted),
          blacklistReason: (partner as any).blacklistReason ?? null,
          blacklistedAt: (partner as any).blacklistedAt ?? null,
          blacklistedBy: (partner as any).blacklistedBy ?? null,
          tier,
          tierLabel,
          tierColor,
          visitsLast3Months,
          threeMonthVisitAvg,
          // CRM hierarchy UI aliases
          firmName: normalizedPartner.company_or_firm_name,
          fullName: normalizedPartner.contact_person_name,
          companyOrFirmName: normalizedPartner.company_or_firm_name,
          contactPersonName: normalizedPartner.contact_person_name,
          assignedToName: normalizedPartner.assigned_to_name,
          isNewCp: normalizedPartner.is_new_cp === true,
        },
        summary: {
          totalClients: allClients.length,
          currentClients: currentClients.length,
          transferredOutClients: transferredOutClients.length,
          transferredOut: transferredOutClients.length,
          siteVisitsDone,
          siteVisits: siteVisitsDone,
          visitsLast3Months,
          threeMonthVisitAvg,
          wonClients,
          disbursed: wonClients,
          dealsCount,
          totalDealAmount,
          totalCommissionAmount,
          dealsByYear,
          tier,
          tierLabel,
          tierColor,
          tierConfig,
          pendingFollowUps,
          deskVisitsCount: partnerDeskVisits.length,
        },
        deals: partnerDeals,
        clients: allClients,
      };
    });
    if (isUnfilteredAdmin) {
      await this._redisSetJson(HubApiService.REDIS_HIERARCHY_KEY, result, 45);
    }
    return result;
  }
}

export const hubApiService = new HubApiService();
