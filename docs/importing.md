# Importing

## From Doorstop

```text
skein import doorstop docs/sys docs/srs docs/des docs/tst
```

Each directory named is a Doorstop document (it has a `.doorstop.yml`). The import changes it in place:

- every item (`SRS-001.md`, or `SRS-001.yml`) is rewritten as a Skein item file, `SRS-001.md`, with TOML front matter;
- `.doorstop.yml` becomes an item type, `.skein/types/srs.toml`;
- the directory is added to the sources in `.skein/config.toml`, which is made when the repository is not a Skein project yet;
- a link type `parent` is made, with `review = true`.

Because the files stay where they are, git shows each item's history through the import. **Commit before importing**: the import is then one diff to look over, and `git checkout .` undoes it. Nothing but the documents named and `.skein/` is touched; a file in the directory whose name does not start with the document's prefix is left alone.

### What becomes of what

| Doorstop | Skein |
| --- | --- |
| the item's file name (`SRS-001`) | its `id` |
| `prefix`, `digits`, `sep` | the item type's numbered IDs (`prefix`, `digits`, `separator`) |
| an item named instead of numbered (`SRS-PURPOSE`) | allowed by `names = true` in the item type |
| `active: false` | `status = "removed"` |
| `links` | `parent` links |
| a link with a stamp | recorded as reviewed, as its target is now |
| `normative`, `derived`, `level`, `ref` | attributes of the same names (the booleans only where they differ from Doorstop's defaults) |
| `references` | the attribute `references`: the paths, separated by commas |
| `category` | the item's category, when every active item of the document has one; otherwise the attribute `doorstop-category` |
| `status`, and any attribute named like a key Skein reads itself | an attribute with `doorstop-` before its name (`doorstop-status`) |
| every other attribute | an attribute of the same name |
| the attributes the document lists as `reviewed` | attributes marked `normative = true`, so that a change to them changes the item's fingerprint |
| `header` and `text` (items kept as YAML) | a heading and the text |
| `reviewed` (the item's own stamp) | left out |

### Reviews

Doorstop's stamps are hashes that only Doorstop can compute, so they cannot be carried over one for one. A link that had a stamp is recorded as reviewed against its target as it is at the import. That is right when Doorstop reported no suspect links beforehand, so **run `doorstop` first and clear what it reports**, then import. A link that had no stamp is left for `skein review`.

### Afterwards

Run `skein check`. Things to look at by hand:

- `doorstop-status`: Doorstop projects often keep a status of their own. If it is the item's lifecycle, make its values the item type's `statuses` and rename the key to `status` in the items.
- `verification-method` or the like: Skein has `verification`, with the methods the item type allows.
- Doorstop's `references` point from an item to the code. Skein reads the other direction, a citation in the code (`// Implements SRS-012.`), which cannot go stale unnoticed; see [writing items](writing-items.md).

### Options

| Option | What it does |
| --- | --- |
| `--headings-as-text` | Doorstop's non-normative items (headings, introductions) become plain Markdown: narrative text, not items. An item that another links to stays an item. |
| `--status-from NAME` | The values of the attribute `NAME` (for example `status`) become the items' statuses, and the item type's lifecycle; `removed` stays the status of removed items. |
| `--verification-from NAME` | The same for Skein's verification method (for example `verification-method`). |

Values are put in lowercase, with other characters as `-`: `In Review` becomes `in-review`.

## From a CSV file

```text
skein import csv requirements.csv --type srs --to docs/requirements
```

Each row becomes an item file in the directory: for requirements that arrive from a spreadsheet or an export of another tool, and for a standard the project must comply with, kept as items of its own that the project's items link to.

The first row names the columns:

| Column | Becomes |
| --- | --- |
| `id` (or the one `--id-column` names) | the item's ID, and its file's name |
| `text` (or the one `--text-column` names) | the item's text |
| `status`, `category`, `verification` | that |
| a column named after a link type | links: the IDs in the cell, separated by commas, semicolons or spaces |
| any other column | an attribute, named as the column in lowercase, with `-` for spaces |

Empty cells are left out. Names are matched without regard to case, so `ID` and `Text` are found. The file is CSV as spreadsheets write it: fields in quotes may hold commas, quotes (doubled) and line ends; semicolons are taken as the delimiter when the first line has more of them than commas.

When the project has no item type of the name given, one is made: with an attribute for each such column, and the ID scheme the IDs show (`SWE-013`: numbered; `sys.start`: hierarchical). When it has one, the type is left as it is, and `skein check` says what the items do not fit. The directory is added to the project's sources unless it is one already.

Nothing is written unless every row can be an item. An item file that is already there stops the import, unless `--replace` is given: that is how a newer export of the same list is brought in, and `git diff` then shows what changed in it.

## From a ReqIF file

```text
skein import reqif srs.reqif --type srs --to docs/requirements
```

ReqIF is how DOORS and other requirements tools exchange requirements; `skein export reqif` writes it too. Each spec object becomes an item file, as each row of a CSV file does (see above for the item type, the directory, `--replace` and what is refused), in the order of the file's specifications:

| In the ReqIF file | Becomes |
| --- | --- |
| the attribute `id`, else `ReqIF.ForeignID` (DOORS's object number), else the object's identifier | the item's ID |
| the XHTML attribute `text` or `ReqIF.Text`, else the first XHTML one | the item's text, as Markdown: paragraphs, lists, line breaks, bold, italics, code and links |
| the object's identifier | the attribute `reqif`, to find it again (and `ReqIF.ForeignID`, when there is one, the attribute `reqif-foreign-id`) |
| `ReqIF.Name` (an object's title, as Jama Connect writes it) | the attribute `title` |
| an attribute `status`, `category` or `verification` | that |
| a spec relation | a link of the type named as the relation type, when the project has that link type, to the item its target became |
| any other attribute | an attribute named as its long name; an enumeration gives its values' names |

Declare the link types before importing, so that relations become links. Attributes named `type` or `text` that are not the text become `reqif-type` and `reqif-text`. A newer export of the same specification is brought in with `--replace`; `skein diff` and `git diff` show what changed. A `.reqifz` file is a ZIP archive: unpack it first.

## With Jama Connect

Jama Connect exchanges requirements as ReqIF, through its Data Exchange or Jama Connect Interchange, so a Skein project works beside one kept in Jama through `skein export reqif` and `skein import reqif`; no connection to Jama is needed.

- **Skein to Jama:** `skein export reqif --profile NAME > items.reqif`, then import the file in Jama. Map each spec object type (one per item type) to a Jama item type, `ReqIF.Text` to the item's description, `id` to its name or a field of its own, and each spec relation type (one per link type) to a relationship type. Use Data Exchange in its Exchange mode, or Interchange matching items on the `id` field, so that the identifiers are kept: a later export from Skein then updates the same Jama items instead of making new ones, since Skein's identifiers come from the IDs.
- **Jama to Skein:** export the project or set from Jama as ReqIF, with the relationships and both ends of each, then `skein import reqif that-export.reqif --type TYPE --to DIR`. The ID comes from an attribute `id`, else `ReqIF.ForeignID` (map Jama's ID or document key there), else the object's identifier; `ReqIF.Name` becomes the attribute `title` and `ReqIF.Text` the text. Declare the link types first, named as Jama's relationship types, so that relationships become links.
- **Through a spreadsheet:** Jama's Excel export and import, with `skein export items` and `skein import csv`, carry the items and their fields, but not relationships.

Which of these a Jama instance offers depends on its edition and setup. Skein can also read and write Jama itself, through Jama's REST API: below, and [the forge](forge.md#jama-connect) for keeping Jama to the items.

### Through Jama's REST API

`skein import jama PROJECT --jama-type KEY --type TYPE --to DIR` reads the items of one Jama item type of a project, page by page, and makes an item file of each, as `import reqif` does:

```sh
export JAMA_URL=https://example.jamacloud.com
export JAMA_CLIENT_ID=... JAMA_CLIENT_SECRET=...   # an API client, from Jama's profile page
skein import jama 42 --jama-type REQ --type requirement --to docs/requirements
skein import jama 42 --jama-type TC --type test --to docs/tests
```

`PROJECT` is the project's id, as in Jama's URL of it; `KEY` is the item type's key (`REQ`, `TC`). One Jama item type goes to one Skein type, since a type's IDs follow one scheme: the ID is the item's document key (`RVR-REQ-12`), and the type `skein import` makes, when the project has none of the name, is numbered with that key's prefix. The description (HTML) becomes the text, as Markdown; the name the attribute `title`; the item's id `jama` and its type `jama-type`. Each relationship from the item becomes a link of the type named as the relationship type (`verified-by`), to the item it goes to, of whatever type: import its type too, and the link has its target. Declare the link types first, so that relationships become links rather than attributes.

The sign-in comes from the environment, never from the repository: an API client's `JAMA_CLIENT_ID` and `JAMA_CLIENT_SECRET` (OAuth client credentials), else a user's `JAMA_USERNAME` and `JAMA_PASSWORD` (basic authentication, which an instance with single sign-on refuses). They go only over https, to the server `JAMA_URL` names: set it, even where the project has a `.skein/jama.toml`. Its `url` is used only when it is on that server; one that names another server is refused, so that a repository cannot send your credentials to a server of its writer's. Jama limits its REST API to users with a creator license.
