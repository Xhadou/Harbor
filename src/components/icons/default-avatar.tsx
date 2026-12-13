import defaultAvatar from "@/assets/default-avatar.png";

export function DefaultAvatar({ className }: { className?: string }) {
  return (
    <img
      src={defaultAvatar}
      alt=""
      draggable={false}
      className={`${className ?? ""} object-cover`}
    />
  );
}
