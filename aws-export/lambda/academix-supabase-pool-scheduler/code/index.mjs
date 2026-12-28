// academix-supabase-pool-scheduler: the database (update_pool_status) says when a game's next step is due, and this makes it happen then.
import { SQSClient, SendMessageCommand } from '@aws-sdk/client-sqs';
import { SchedulerClient, CreateScheduleCommand } from '@aws-sdk/client-scheduler';
import { plan, readStep } from './clock.mjs';

const sqs = new SQSClient({}), scheduler = new SchedulerClient({});
const reply = (statusCode, body) => ({ statusCode, body: JSON.stringify(body) });

export const handler = async (event, context) => {
  // Never log the event itself: its headers carry the scheduler's token.
  const step = readStep(event);
  if (!step) { console.error('unreadable step', event?.requestContext?.requestId); return reply(400, { error: 'Missing or unreadable record' }); }
  try {
    const p = plan(step.at);
    if (p.queue !== undefined) {
      await sqs.send(new SendMessageCommand({ QueueUrl: process.env.CLOCK_QUEUE_URL, DelaySeconds: p.queue, MessageBody: JSON.stringify({ pools_id: step.pools_id, previous_task: step.task }) }));
    } else {
      await scheduler.send(new CreateScheduleCommand({
        Name: `PoolWake-${step.pools_id}-${step.at}`.slice(0, 64), GroupName: 'pools_scheduler', State: 'ENABLED', FlexibleTimeWindow: { Mode: 'OFF' },
        ScheduleExpression: `at(${p.wakeAt})`, ScheduleExpressionTimezone: 'UTC', ActionAfterCompletion: 'DELETE',
        Target: { Arn: context.invokedFunctionArn, RoleArn: process.env.EVENTBRIDGE_ROLE_ARN, Input: JSON.stringify({ body: { record: { pools_id: step.pools_id, task: step.task, utc_execution_time: new Date(step.at).toISOString() } } }) },
      }));
    }
    console.log('step', step.pools_id, step.task, p);
    return reply(200, { message: 'Step set', ...p });
  } catch (err) {
    // The same wake-up asked for twice is already there.
    if (err?.name === 'ConflictException') return reply(200, { message: 'Already set' });
    console.error('step not set', step.pools_id, step.task, err?.name, err?.message);
    return reply(500, { error: 'Failed to schedule job' }); // quiz_sweep_overdue_pools picks the game up
  }
};
