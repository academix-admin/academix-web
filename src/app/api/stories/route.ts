import { NextResponse } from 'next/server';
import data from '@/lib/story/stories.json';

/** The stories, for the app: the same file the website plays, so a new one needs no new app. */
export const dynamic = 'force-static';
export const revalidate = 3600;
export const GET = () => NextResponse.json(data, { headers: { 'Cache-Control': 'public, max-age=3600, stale-while-revalidate=86400' } });
