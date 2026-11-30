export const dynamic = "force-dynamic";

export function GET() {
  // Use the signed build's application-identifier. It is public and need
  // not have the same prefix as the development team identifier.
  const appId = process.env.RIMIAM_IOS_CREDENTIAL_APP_ID;
  if (!appId || !/^[A-Z0-9]{10}(?:\.[a-zA-Z0-9-]+){2,}$/.test(appId))
    return new Response(null, { status: 404 });
  return Response.json({ webcredentials: { apps: [appId] } });
}
