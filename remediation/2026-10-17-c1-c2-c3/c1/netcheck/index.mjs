// TEMPORARY Lambda for runbook step A3, deleted in the same step. Runs in the new private subnets
// and proves the NAT path before make_payment moves onto it: the egress IP is the new Elastic IP,
// and Flutterwave, Supabase and the AWS APIs make_payment uses are all reachable. It sends no
// credentials anywhere and needs no secrets.
import { STSClient, GetCallerIdentityCommand } from '@aws-sdk/client-sts';

const reach = async (url) => {
  try {
    const r = await fetch(url, { signal: AbortSignal.timeout(8000) });
    return r.status;              // any HTTP status (401 included) means "reachable"
  } catch (e) {
    return `unreachable: ${e.message}`;
  }
};

export const handler = async () => {
  const egressIp = (await (await fetch('https://checkip.amazonaws.com', { signal: AbortSignal.timeout(5000) })).text()).trim();
  let awsApi;
  try {
    const id = await new STSClient({}).send(new GetCallerIdentityCommand({}));
    awsApi = `ok (${id.Account})`;
  } catch (e) {
    awsApi = `unreachable: ${e.message}`;
  }
  return {
    egressIp,
    flutterwave: await reach('https://api.flutterwave.com/v3/banks/NG'),
    supabase: await reach(`${process.env.SUPABASE_URL}/rest/v1/`),
    awsApi,
  };
};
