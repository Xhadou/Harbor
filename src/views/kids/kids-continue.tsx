import { ContinueCard } from "@/components/continue-card";
import { Row } from "@/components/row";
import { useAuth } from "@/lib/auth";
import { useContinueWatchingItems } from "@/lib/continue-watching";
import { dismissCw } from "@/lib/cw-dismiss";
import { useT } from "@/lib/i18n";

/** What the child left part-way, first on the page as it is on Home. */
export function KidsContinue() {
  const t = useT();
  const { authKey } = useAuth();
  const items = useContinueWatchingItems();
  if (items.length === 0) return null;
  return (
    <Row
      title={t("Continue Watching")}
      min={260}
      shape="landscape"
      scrollKey="kids:cw"
      scrollAnchorKey={items[0]._id}
    >
      {items.map((item) => (
        <ContinueCard
          key={item._id}
          item={item}
          onDismiss={(it) => dismissCw(it, authKey, { acknowledged: true })}
        />
      ))}
    </Row>
  );
}
