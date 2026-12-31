import silver from "@/assets/app-icons/silver.png";
import ember from "@/assets/app-icons/ember.png";
import honey from "@/assets/app-icons/honey.png";
import moss from "@/assets/app-icons/moss.png";
import tide from "@/assets/app-icons/tide.png";
import dusk from "@/assets/app-icons/dusk.png";
import plum from "@/assets/app-icons/plum.png";
import rose from "@/assets/app-icons/rose.png";
import blackCat from "@/assets/app-icons/black-cat.png";
import cream from "@/assets/app-icons/cream.png";
import blueprint from "@/assets/app-icons/blueprint.png";
import pixel from "@/assets/app-icons/pixel.png";

export type AppIconPreset = { id: string; label: string; src: string };

// The pictures are written by docs/identity/v2/choice-icons.mjs.
export const APP_ICON_PRESETS: AppIconPreset[] = [
  { id: "silver", label: "Silver", src: silver },
  { id: "ember", label: "Ember", src: ember },
  { id: "honey", label: "Honey", src: honey },
  { id: "moss", label: "Moss", src: moss },
  { id: "tide", label: "Tide", src: tide },
  { id: "dusk", label: "Dusk", src: dusk },
  { id: "plum", label: "Plum", src: plum },
  { id: "rose", label: "Rose", src: rose },
  { id: "black-cat", label: "Black Cat", src: blackCat },
  { id: "cream", label: "Cream", src: cream },
  { id: "blueprint", label: "Blueprint", src: blueprint },
  { id: "pixel", label: "Pixel", src: pixel },
];
