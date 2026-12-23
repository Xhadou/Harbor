// Answers of the current app's content advisory parser, for the native Mac app's tests
// (macos/Harbor/Tests/HarborKitTests/ContentAdvisoryTests.swift). From the root:
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-advisory-goldens.mjs
import { writeFileSync } from "node:fs";
import { generateCsmSlugs, parseCsmHtml } from "../src/lib/providers/csm-parser.ts";

const titles = [
  ["Dune: Part Two", "2024"],
  ["The Office", "2005–2013"],
  ["Fast & Furious", "2009"],
  ["Amélie", "2001"],
  ["Schindler's List", null],
  ["Star Wars - A New Hope", "1977"],
  ["WALL·E", "2008"],
  ["Андрей", "1966"],
  ["", "2000"],
  ["And", "1999"],
  ["The Lord of the Rings: The Two Towers", "2002"],
];
const pad = " ".repeat(60);
const pages = [
  `${pad}"amplitude_props": {"csm_review_rating_age":13,"csm_review_rating_overall":4,"csm_title_industry_rating_mpaa":"PG-13","csm_review_rating_details_violence":4,"csm_review_rating_details_sex":2,"csm_review_rating_details_language":3,"csm_review_rating_details_drugs":0,"csm_user_member_type":"anonymous"}`,
  `${pad}"amplitude_props":{"csm_review_rating_age":"16","csm_title_industry_rating_tv":"TV-MA","csm_content_type":"tv","csm_review_rating_details_violence":"5"}, x`,
  `${pad}"csm_content_grid":"violence:3, sexual:1,language:x, drugsalcohol:5","csm_age_rating":"10","csm_outside_rating":"PG"`,
  `${pad}"csm_outside_rating":"NR"`,
  `${pad}<span class="rating__age" data-x>\n age 8+</span>`,
  `${pad}"csm_outside_rating": "R"`,
  `${pad}nothing here`,
  "short",
];
writeFileSync(
  "macos/Harbor/Tests/HarborKitTests/Fixtures/content-advisory.json",
  JSON.stringify(
    {
      slugs: titles.map(([title, year]) => ({ title, year, slugs: generateCsmSlugs(title, year) })),
      pages: pages.map((html) => {
        const a = parseCsmHtml(html);
        return {
          html,
          advisory: a && { badge: a.badgeRating, severities: a.categories.map((c) => c.severity) },
        };
      }),
    },
    null,
    1,
  ) + "\n",
);
