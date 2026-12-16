# Report photo permissions — optional direct-read ACL design

The app reads private report photos through the deployed `report-photo-url` Edge Function. It uses the caller's Firebase ID token to ask Firestore Security Rules whether the caller may read the project and photo mapping, then proxies the authorized image bytes from private Storage. The legacy short-lived signed-URL response remains available to older app builds. The Supabase `service_role` key stays in the Edge Function environment. This flow does not require a public bucket or a broad Storage `SELECT` policy.

`report_photo_read_acl.sql` remains a manual design template for a future direct-Storage-read ACL. It is **not** required by the app flow, is **not** deployed automatically, and must not be executed unchanged. Its empty ACL denies every read.

If that alternative is ever adopted, first:
1. Implement trusted backend synchronization of active Firestore users, canonical roles and project assignments into the ACL. Never accept these permissions directly from a client. Remove memberships promptly on deactivation, role changes and reassignment.
2. Protect Firestore role/assignment fields against client privilege escalation. The repository currently includes broad signed-in write rules; those are not a secure authority for a role synchronization service without further restrictions.
3. Backfill exact Storage object-to-project mappings using verified Firestore photo/report records. Do not infer project ownership merely from a client-supplied filename. Register future uploads using the trusted backend as well.
4. Insert verified memberships and object mappings at the marked point in the SQL transaction before replacing the old read policy.
5. Confirm Firebase third-party authentication issues accepted tokens with the expected issuer and the `authenticated` database role. This design uses the token's string `sub`, not UUID-only `auth.uid()`.
6. Test with real accounts: the main supervisor and department manager can read all permitted report photos; a project supervisor can read only assigned-project photos; inactive users and other roles are denied.

The Storage `INSERT` policies are separate and still require a security review before claiming full project-isolated write access.
