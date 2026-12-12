# Report photo permissions — pending backend integration

`report_photo_read_acl.sql` is a manual design template, **not a deployed policy or an automatic migration**. Do not execute it unchanged. The app's authenticated image download fix does not itself grant Storage SELECT access.

Intended permissions:
- `general_manager` (including legacy `admin` after trusted normalization): all report projects.
- `projects_dept_manager`: all report projects.
- `project_supervisor`: assigned projects only.
- Inactive users and all other roles: no access through this policy.

Before deployment:
1. Implement trusted backend synchronization of active Firestore users, canonical roles and project assignments into the ACL. Never accept these permissions directly from a client. Remove memberships promptly on deactivation, role changes and reassignment.
2. Protect Firestore role/assignment fields against client privilege escalation. The repository currently includes broad signed-in write rules; those are not a secure authority for a role synchronization service without further restrictions.
3. Backfill exact Storage object-to-project mappings using verified Firestore photo/report records. Do not infer project ownership merely from a client-supplied filename. Register future uploads using the trusted backend as well.
4. Insert verified memberships and object mappings at the marked point in the SQL transaction before replacing the old read policy. The default empty ACL denies every read.
5. Confirm Firebase third-party authentication issues accepted tokens with the expected issuer and the `authenticated` database role. This design uses the token's string `sub`, not UUID-only `auth.uid()`.
6. Test with real accounts: main supervisor and department manager can read all mapped report photos; a project supervisor can read their own project's photos but not another project's; inactive users and other roles are denied.

No production Supabase policy was changed as part of these repository changes. Upload INSERT policies are also unchanged and require a separate security review before claiming full project-isolated write access.
