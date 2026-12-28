// academix-supabase-pool-worker: moves a game to its next step when the queue says it is time.
import { createClient } from '@supabase/supabase-js';
import { runSteps } from './steps.mjs';

const supabase = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_SERVICE_ROLE_KEY);

export const handler = (event) => runSteps(event, async (pools_id, previous_task) => {
  const { error } = await supabase.rpc('update_pool_status', { p_pools_id: pools_id, p_previous_task: previous_task });
  if (error) throw new Error(error.message);
  console.log('step done', pools_id, previous_task);
});
