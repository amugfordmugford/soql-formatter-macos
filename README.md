# SOQL Formatter for macOS

A small Mac app that turns a pasted list of IDs, emails or names into a ready-to-run SOQL query. It's made for Salesforce admins, developers and analysts.

It works offline and never connects to Salesforce. You copy the finished query and run it wherever you like.

[Watch the demo video](https://youtu.be/iAQJHiZZjVU) (recorded in 2025, before the redesign)

## Example

**Template**

```
SELECT Id, Name, Email
FROM Contact
WHERE Name IN ({variable})
```

**Values**

```
Mary Smith
Pat O'Brien
Mary Smith
```

**Result**

```
SELECT Id, Name, Email
FROM Contact
WHERE Name IN ('Mary Smith', 'Pat O\'Brien')
```

## Features

- **Live result:** the query updates as you type or paste.
- **Flexible input:** separate values with new lines, commas, semicolons or tabs. Values that are already in quotes work too.
- **Safe quoting:** apostrophes and backslashes are escaped, and spaces inside values are kept.
- **Duplicates removed:** exact duplicates are dropped, and the app shows how many. The 15- and 18-character forms of an ID count as the same record.
- **ID checks:** when you match against an ID field, the app points out values that aren't Salesforce IDs and IDs for the wrong object.
- **Email checks:** when you match against an email field, incomplete addresses and likely typos like `gmial.com` are pointed out.
- **Phone formats:** when you match against a phone field, each Canadian or US number is also looked up in other common formats. You can turn this off under the values.
- **Find Missing:** paste the results from Salesforce to see which of your values weren't returned (⇧⌘M).
- **Suggestions:** object and field names appear as you type, if you've imported them. Press Return or Tab to insert one, and use the arrow keys to choose another.
- **Tidy Layout:** puts each part of a one-line query on its own line (⇧⌘L).
- **Colour coding:** keywords, objects, fields and values each have their own colour.
- **Syntax hints:** common slips are pointed out as you type, like a missing comma, parenthesis or `AND`. When the fix is clear, the app shows it in green and you can apply it with ⌘↩.
- **Length warning:** you're told when a query is over Salesforce's limit of 100,000 characters.
- **Salesforce field names:** import objects from the Salesforce CLI to pick fields from a list, catch misspelled ones and leave numbers and dates unquoted.
- **Saved queries:** templates save automatically, and you can group them into folders. Deleted queries can be restored for 30 days.
- **Sync between Macs:** keep saved queries and imported field names in a folder in iCloud Drive, Dropbox or OneDrive.

## Using the app

1. Select a saved query, or press ⌘N to create one.
2. Put `{variable}` in the template where the values should go, usually inside `IN ( )`. If it goes missing, **Insert {variable}** puts it back.
3. Paste your values.
4. Click **Copy Query** or press ⇧⌘C.

A query that doesn't need pasted values can leave out `{variable}`, for example `WHERE CreatedDate = TODAY`.

Values are treated as text and put in single quotes. If you've imported the object, number, date and true/false fields are left unquoted.

To organize queries, right-click one and choose **Move to Folder**, or drag it onto a folder.

## Adding Salesforce field names

You need the [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli), logged in to your org. The app itself never connects to Salesforce.

1. Find your org's alias with `sf org list`.
2. Export the objects you use. This reads object descriptions, never records.

   ```bash
   ./scripts/export-fields.sh my-org Contact Account Opportunity
   ```

3. In the app, click **Import Folder…** in the Fields panel and choose the folder the script names.

If you import more than one org, choose which one each query is for in the **Org** menu. The choice is saved with the query.

Choose the object in the **From** menu to see its fields. Click a field to add it to the query or remove it. Right-click one to filter by it. Turn on **Only fields in this query** to list just the ones it uses. Run the export and import again when fields change in Salesforce.

The app has these commands ready to copy, filled in with your orgs and objects: choose **Help › Terminal Commands** (⌘T). The ones for updating the code and building a zip for your other Macs are there too. Set the project folder at the top of that window once on each Mac. The app's version and build date are at the bottom, so you can check that your Macs match.

## Syncing saved queries

1. Click **Set up sync…** at the bottom of the sidebar, or open Settings (⌘,).
2. Choose a folder in iCloud Drive, Dropbox or OneDrive.
3. On your other Mac, wait for `SOQL Formatter Queries.json` to appear in that folder, then choose the same folder in the app.

If the same query is changed on two Macs, the newest change wins. Use the same version of the app on each Mac.

Saved queries sync with their names, folders and orgs. Imported Salesforce object and field names sync too, in `SOQL Formatter Fields.json`, so you only need to import them on one Mac. The values you paste are never saved or synced, but anything you type directly into a template is.

## Build and run

You need macOS 26 or later and Xcode 26 or later.

```bash
git clone https://github.com/amugfordmugford/soql-formatter-macos.git
cd soql-formatter-macos
open SOQLFormatter.xcodeproj
```

In Xcode, choose your own team under **Signing & Capabilities**, then press ⌘R.

To run the tests, press ⌘U or use:

```bash
xcodebuild test -project SOQLFormatter.xcodeproj -scheme SOQLFormatter -destination 'platform=macOS'
```

## Ideas for later

- Recently used queries
- Splitting long lists into several queries

## License

[MIT](LICENSE)

## Author

**Andrew Mugford**, Certified Salesforce Administrator  
GitHub: [@amugfordmugford](https://github.com/amugfordmugford)
