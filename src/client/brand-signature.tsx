"use client";
import Image from "next/image";

/** Decorative canonical mark for the assistant's message byline. */
export function EmmeMessageMark() {
  return (
    <Image
      src="/brand/rimiam-mark.svg"
      width={18}
      height={18}
      className="emme-message-mark"
      alt=""
      unoptimized
    />
  );
}

/** Decorative mark; the containing link/button supplies its accessible name. */
export function BrandSignature() {
  return (
    <span className="brand-signature" aria-hidden="true">
      <Image
        className="brand-mark"
        src="/brand/rimiam-mark.svg"
        alt=""
        width={48}
        height={48}
        unoptimized
      />
      <span className="brand-name">rimiam</span>
    </span>
  );
}
