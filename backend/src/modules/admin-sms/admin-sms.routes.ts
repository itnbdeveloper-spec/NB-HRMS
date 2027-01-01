import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requireRole } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { smsService } from '../crm/sms.service';

export const adminSmsRouter = Router();

adminSmsRouter.use(requireAuth);
adminSmsRouter.use(requireRole(['ADMIN']));

adminSmsRouter.get('/config', async (_req: Request, res: Response) => {
  try {
    const config = await smsService.getConfig('NB_DEVELOPER');
    return res.json(ok(config));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to fetch SMS configuration'));
  }
});

adminSmsRouter.put('/config', async (req: Request, res: Response) => {
  try {
    const authUser = (req as any).user;
    const body = { ...(req.body || {}) };
    body.sendOn = {
      visitorCheckIn: body.sendOn?.visitorCheckIn !== false,
      visitorSchedule: body.sendOn?.visitorSchedule !== false,
      preSalesLead: false,
      crmAutomation: false,
    };
    const config = await smsService.updateConfig(body, 'NB_DEVELOPER', authUser?.id);
    if (body.visitorCheckInMessage !== undefined || body.visitorScheduleMessage !== undefined) {
      try {
        const { visitorService } = await import('../visitors/visitor.service');
        await visitorService.updateConfig(undefined, {
          messageTemplates: {
            ...(body.visitorCheckInMessage !== undefined
              ? { smsCheckInTemplate: String(body.visitorCheckInMessage || '') }
              : {}),
            ...(body.visitorScheduleMessage !== undefined
              ? { smsScheduleTemplate: String(body.visitorScheduleMessage || '') }
              : {}),
          },
        });
      } catch (_) {}
    }
    return res.json(ok(config));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to update SMS configuration'));
  }
});

adminSmsRouter.get('/usage', async (_req: Request, res: Response) => {
  try {
    const usage = await smsService.getUsageSummary('NB_DEVELOPER');
    return res.json(ok(usage));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to fetch SMS usage'));
  }
});

adminSmsRouter.get('/logs', async (_req: Request, res: Response) => {
  try {
    const logs = await smsService.getLogs('NB_DEVELOPER');
    return res.json(ok(logs));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to fetch SMS logs'));
  }
});

adminSmsRouter.post('/test', async (req: Request, res: Response) => {
  try {
    const phone = String(req.body?.phone || '').trim();
    const message = String(req.body?.message || 'Test greeting from NB HRMS via MSG91 SMS').trim();
    const templateId = req.body?.templateId ? String(req.body.templateId).trim() : undefined;
    if (!phone) return res.status(400).json(fail('Phone number is required'));
    const result = await smsService.sendSms({
      phone,
      message,
      event: 'TEST',
      templateId,
      scope: 'NB_DEVELOPER',
    });
    return res.json(ok(result));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to send test SMS'));
  }
});
