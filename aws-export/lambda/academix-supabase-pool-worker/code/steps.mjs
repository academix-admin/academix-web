// Runs the steps that are due. `run(pools_id, previous_task)` throws when the database could not be asked.
// Asking twice does nothing the second time: update_pool_status checks which step the game is on.
export async function runSteps(event, run) {
  // The old way in (a schedule made before the queue): one step, straight in the event.
  if (!Array.isArray(event?.Records)) {
    const { pools_id, previous_task } = event?.body ?? {};
    if (!pools_id || !previous_task) return { statusCode: 400, body: JSON.stringify({ error: 'Missing required fields' }) };
    await run(pools_id, previous_task); // thrown: Amazon tries an unanswered call again by itself
    return { statusCode: 200, body: JSON.stringify({ message: 'Pool updated successfully' }) };
  }
  // From the queue: only the steps that failed come back, and after five tries they are set aside where the alarm looks.
  const failed = [];
  await Promise.all(event.Records.map(async (r) => {
    try {
      const { pools_id, previous_task } = JSON.parse(r.body);
      if (!pools_id || !previous_task) throw new Error('unreadable step');
      await run(pools_id, previous_task);
    } catch (e) { console.error('step failed', r.messageId, e?.message); failed.push({ itemIdentifier: r.messageId }); }
  }));
  return { batchItemFailures: failed };
}
