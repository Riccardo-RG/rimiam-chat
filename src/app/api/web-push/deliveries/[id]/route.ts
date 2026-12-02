import { pageLanguage } from "@/app/ui-language-server";
import { sessionFrom, endpoint } from "@/server/http";
import { pushDeliveryTarget } from "@/server/web-push";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return endpoint(async () => {
    const session = await sessionFrom(request);
    const query = new URL(request.url).searchParams;
    const destination = await pushDeliveryTarget(
      session.user.id,
      session.session.id,
      (await params).id,
      query.get("device") ?? "",
      query.get("detail") === "1",
      query.get("research") === "1",
    );
    return { ...destination, locale: (await pageLanguage()).initialLocale };
  });
}
