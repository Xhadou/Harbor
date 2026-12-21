import { useEffect, useMemo, useState } from "react";
import { SoftSwap } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import { PLAY_MAIN } from "./play-kit";

const WM = "https://upload.wikimedia.org/wikipedia/commons/thumb";

const FACTS: Array<{ fact: string; img: string }> = [
  {
    fact: "Octopuses have three hearts and blue blood!",
    img: `${WM}/5/57/Octopus2.jpg/960px-Octopus2.jpg`,
  },
  {
    fact: "A blue whale's heart is as big as a small car.",
    img: `${WM}/1/1c/Anim1754_-_Flickr_-_NOAA_Photo_Library.jpg/960px-Anim1754_-_Flickr_-_NOAA_Photo_Library.jpg`,
  },
  {
    fact: "Starfish can regrow a whole arm if they lose one.",
    img: `${WM}/c/c7/Starfish_montage.png/960px-Starfish_montage.png`,
  },
  {
    fact: "Whales sing songs that travel for miles under the sea.",
    img: `${WM}/6/61/Humpback_Whale_underwater_shot.jpg/960px-Humpback_Whale_underwater_shot.jpg`,
  },
  {
    fact: "Sea otters hold hands while they sleep so they don't float apart.",
    img: `${WM}/0/02/Sea_Otter_%28Enhydra_lutris%29_%2825169790524%29_crop.jpg/960px-Sea_Otter_%28Enhydra_lutris%29_%2825169790524%29_crop.jpg`,
  },
  {
    fact: "Seahorse dads are the ones who carry the babies.",
    img: `${WM}/2/25/Hippocampus_hippocampus_%28on_Ascophyllum_nodosum%29.jpg/960px-Hippocampus_hippocampus_%28on_Ascophyllum_nodosum%29.jpg`,
  },
  {
    fact: "Crabs walk sideways, and they're really fast at it!",
    img: `${WM}/7/71/Cancer_pagurus.jpg/960px-Cancer_pagurus.jpg`,
  },
  {
    fact: "Sharks grow new teeth their whole lives, row after row.",
    img: `${WM}/5/56/White_shark.jpg/960px-White_shark.jpg`,
  },
  {
    fact: "The ocean covers more than half of our whole planet.",
    img: `${WM}/d/db/Pacific_Ocean_as_viewed_from_GOES-18_on_September_23%2C_2023.jpg/960px-Pacific_Ocean_as_viewed_from_GOES-18_on_September_23%2C_2023.jpg`,
  },
  {
    fact: "Some jellyfish can glow in the dark like little lanterns.",
    img: `${WM}/4/44/Jelly_cc11.jpg/960px-Jelly_cc11.jpg`,
  },
  {
    fact: "An octopus can squeeze through a hole the size of a coin.",
    img: `${WM}/0/0b/Enteroctopus_dolfeini.jpg/960px-Enteroctopus_dolfeini.jpg`,
  },
  {
    fact: "Dolphins sleep with one eye open to stay safe.",
    img: `${WM}/b/bc/Tursiops_truncatus_01-cropped.jpg/960px-Tursiops_truncatus_01-cropped.jpg`,
  },
  {
    fact: "A group of fish swimming together is called a school.",
    img: `${WM}/b/b1/Sardines_-_%E9%B0%AF%28%E3%81%84%E3%82%8F%E3%81%97%29.jpg/960px-Sardines_-_%E9%B0%AF%28%E3%81%84%E3%82%8F%E3%81%97%29.jpg`,
  },
  {
    fact: "Sea turtles can live to be more than 100 years old.",
    img: `${WM}/a/a3/Green_sea_turtle_%28Chelonia_mydas%29_Moorea.jpg/960px-Green_sea_turtle_%28Chelonia_mydas%29_Moorea.jpg`,
  },
  {
    fact: "Penguins can't fly in the air, but they fly underwater.",
    img: `${WM}/a/a3/Aptenodytes_forsteri_-Snow_Hill_Island%2C_Antarctica_-adults_and_juvenile-8.jpg/960px-Aptenodytes_forsteri_-Snow_Hill_Island%2C_Antarctica_-adults_and_juvenile-8.jpg`,
  },
  {
    fact: "Coral reefs are built by tiny animals smaller than your fingernail.",
    img: `${WM}/7/76/Blue_Linckia_Starfish.JPG/960px-Blue_Linckia_Starfish.JPG`,
  },
  {
    fact: "Clownfish live safely inside stinging anemones. The stings don't hurt them!",
    img: `${WM}/f/f6/Clown_fish_in_the_Andaman_Coral_Reef.jpg/960px-Clown_fish_in_the_Andaman_Coral_Reef.jpg`,
  },
  {
    fact: "Electric eels can make their own electricity to light up their hunt.",
    img: `${WM}/8/8f/Electric-eel.jpg/960px-Electric-eel.jpg`,
  },
];

function shuffled(seed: number): number[] {
  const order = FACTS.map((_, i) => i);
  let s = seed;
  for (let i = order.length - 1; i > 0; i--) {
    s = (s * 9301 + 49297) % 233280;
    const j = Math.floor((s / 233280) * (i + 1));
    [order[i], order[j]] = [order[j], order[i]];
  }
  return order;
}

export function OceanFacts() {
  const t = useT();
  const [seed] = useState(() => Math.floor(Math.random() * 233280));
  const order = useMemo(() => shuffled(seed), [seed]);
  const [idx, setIdx] = useState(0);
  const [imgFailed, setImgFailed] = useState(false);
  const fact = FACTS[order[idx % order.length]];

  useEffect(() => {
    setImgFailed(false);
  }, [idx]);

  useEffect(() => {
    const next = FACTS[order[(idx + 1) % order.length]];
    const pre = new Image();
    pre.src = next.img;
  }, [idx, order]);

  return (
    <div className="flex h-full min-h-0 flex-col items-center gap-5">
      <SoftSwap
        swapKey={idx}
        className="relative min-h-0 w-full max-w-[1100px] flex-1 overflow-hidden rounded-2xl bg-elevated"
      >
        {!imgFailed && (
          <img
            src={fact.img}
            alt=""
            draggable={false}
            onError={() => setImgFailed(true)}
            className="absolute inset-0 h-full w-full object-cover"
          />
        )}
        <div className="absolute inset-0 bg-gradient-to-t from-black/85 via-black/25 to-transparent" />
        <div className="absolute inset-x-0 bottom-0 flex items-end justify-between gap-8 p-8">
          <p className="max-w-[720px] text-[clamp(22px,2.6vw,32px)] font-semibold leading-snug text-white">
            {fact.fact}
          </p>
          <span className="shrink-0 text-[12px] text-white/60">Wikimedia Commons</span>
        </div>
      </SoftSwap>
      <button type="button" onClick={() => setIdx((i) => i + 1)} className={PLAY_MAIN}>
        {t("Another one")}
      </button>
    </div>
  );
}
