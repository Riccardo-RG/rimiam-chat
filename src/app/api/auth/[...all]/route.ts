import { toNextJsHandler } from "better-auth/next-js";
import { auth } from "@/server/auth";
import { nativeSocialRedirect } from "@/server/native-social";
import { registrationReturn } from "@/shared/account-navigation";
const identity = toNextJsHandler(auth);
export async function GET(request: Request) {
  // Verification emails sent by older Web clients can still carry a workspace URL.
  // Other callbacks, including native OAuth and password recovery, belong to their own flows.
  const url = new URL(request.url);
  const callback = url.searchParams.get("callbackURL");
  if (url.pathname === "/api/auth/verify-email" && callback?.startsWith("/?")) {
    const destination = registrationReturn(callback);
    if (destination !== callback) {
      url.searchParams.set("callbackURL", destination);
      request = new Request(url, {
        headers: request.headers,
        signal: request.signal,
      });
    }
  }
  return nativeSocialRedirect(request, await identity.GET(request));
}
export async function POST(request: Request) {
  return nativeSocialRedirect(request, await identity.POST(request));
}
