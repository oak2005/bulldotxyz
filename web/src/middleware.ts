import { NextResponse } from 'next/server';
import type { NextRequest } from 'next/server';

export function middleware(request: NextRequest) {
  const response = NextResponse.next();
  const country = request.headers.get('x-vercel-ip-country');
  const isUs = country?.toUpperCase() === 'US';

  response.cookies.set('geo_us', isUs ? '1' : '0', {
    path: '/',
    sameSite: 'lax',
    httpOnly: false,
  });

  return response;
}

export const config = {
  matcher: ['/((?!_next/static|_next/image|favicon.ico).*)'],
};
