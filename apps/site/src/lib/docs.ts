export interface DocPage {
  /** Path from the site root, with a trailing slash. */
  path: string;
  title: string;
  /** One sentence for the meta description and the page lead. */
  summary: string;
  icon?: string[];
}

export interface DocGroup {
  label: string;
  pages: DocPage[];
}

export interface DocSection {
  id: string;
  label: string;
}

const ring = "M12 4a8 8 0 1 0 0 16a8 8 0 0 0 0-16z";

export const groups: DocGroup[] = [
  {
    label: "Getting started",
    pages: [
      {
        path: "docs/",
        title: "Quick start",
        summary: "Add graphql-zig-server to a Zig project, define one field, and serve it on GET and POST /graphql.",
        icon: ["M7 4v16l13-8z"],
      },
    ],
  },
  {
    label: "Guide",
    pages: [
      {
        path: "docs/schema/",
        title: "Schema",
        summary: "A schema is a constant: a list of types, their fields, and the names of the root types.",
        icon: ["M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z", "M14 3v5h5"],
      },
      {
        path: "docs/queries/",
        title: "Queries",
        summary: "Add a field to Query and write the resolver that answers it with a string, an object, or a list.",
        icon: ["M8 8h3M8 12h8M8 16h5", "M4 4h16v16H4z"],
      },
      {
        path: "docs/arguments/",
        title: "Arguments",
        summary: "Read arguments and variables in a resolver, check them, and reject the ones it cannot use.",
        icon: ["M4 7h10", "M18 7h2", "M4 17h4", "M12 17h8", "M16 5v4", "M10 15v4"],
      },
      {
        path: "docs/objects/",
        title: "Objects",
        summary: "Define an object type, build its value in a resolver, nest one object in another, and resolve a field from its parent.",
        icon: [
          "M8 4H7a2 2 0 0 0-2 2v4l-2 2 2 2v4a2 2 0 0 0 2 2h1",
          "M16 4h1a2 2 0 0 1 2 2v4l2 2-2 2v4a2 2 0 0 1-2 2h-1",
        ],
      },
      {
        path: "docs/scalars/",
        title: "Scalars",
        summary: "Return String, Int, Float, Boolean, and ID values, lists of them, and a custom scalar such as Date.",
        icon: ["M5 9h14", "M5 15h14", "M10 4 8 20", "M16 4l-2 16"],
      },
      {
        path: "docs/mutations/",
        title: "Mutations",
        summary: "Add a Mutation type, store what a request sends, and keep that state safe across requests and threads.",
        icon: ["M4 4h16v16H4z", "M12 8v8", "M8 12h8"],
      },
      {
        path: "docs/subscriptions/",
        title: "Subscriptions",
        summary: "Add a Subscription type. A subscription is answered once, in the HTTP response.",
        icon: [ring, "M12 11a1 1 0 1 0 0 2a1 1 0 0 0 0-2z"],
      },
      {
        path: "docs/errors/",
        title: "Errors",
        summary: "Reject a bad request, report a failure, and know what the client receives in each case.",
        icon: ["M12 4 3 20h18z", "M12 10v4", "M12 17v.5"],
      },
      {
        path: "docs/testing/",
        title: "Testing",
        summary: "Run an operation against the schema in a Zig test, without a server or a socket.",
        icon: [ring, "m8.5 12 2.5 2.5 4.5-5"],
      },
    ],
  },
  {
    label: "Reference",
    pages: [
      {
        path: "reference/",
        title: "Reference",
        summary: "serve, the schema types, Ctx, Value, Input, execute, the HTTP contract, and what is not supported.",
      },
    ],
  },
];

export const pages: DocPage[] = groups.flatMap((group) => group.pages);

export function pageAt(path: string): DocPage {
  const page = pages.find((item) => item.path === path);
  if (!page) throw new Error(`No docs page at ${path}`);
  return page;
}

export function groupOf(path: string): DocGroup {
  const group = groups.find((item) => item.pages.some((page) => page.path === path));
  if (!group) throw new Error(`No docs group holds ${path}`);
  return group;
}

export function neighbours(path: string): { prev?: DocPage; next?: DocPage } {
  const index = pages.findIndex((item) => item.path === path);
  return { prev: pages[index - 1], next: pages[index + 1] };
}
