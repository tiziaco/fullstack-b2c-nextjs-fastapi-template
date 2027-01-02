# Account

**Status:** `shipped`
**Scope:** how a person gets an account, what the two roles mean, the profile, and deleting
an account.
**Related:** [Clerk setup](../../setup/clerk.md) ·
[how the server authenticates a request](../../../server/docs/authentication.md)

This is a consumer app: anyone can sign up, and each account belongs to one person. There
are no organizations, teams or invitations.

## 1. Sign-up and sign-in

Clerk, the identity provider, runs both forms, and the app shows them on its own `/sign-up`
and `/sign-in` pages.

- **Sign-up is public.** It needs an email address, which is confirmed with a code sent to
  it.
- **Sign-in** uses the email address and password.
- **There is no second factor.**

These choices are settings in
[`scripts/clerk/config.json`](../../../scripts/clerk/config.json). Anything that file does not
set, such as social sign-in, follows the Clerk instance.

After either form, the person lands on the page they were trying to reach, or `/home`. Every
page except those two forms needs a signed-in user.

Signing out ends the session and returns to `/sign-in`.

## 2. Roles

An account has at most one role for the whole platform.

| Role | What it adds |
|---|---|
| `user` | Nothing yet: no feature asks for it |
| `admin` | Access to admin-only endpoints. The template ships one, a check that the role works |

- **A new account has no role.** Sign-up does not assign one. Everything in the template
  except the admin-only endpoint works without a role.
- **A role is assigned in Clerk**, by whoever runs the platform
  ([how](../../setup/clerk.md#1-set-the-platform-role-on-your-users)). There is no screen for
  it in the app. A change applies the next time the person's session token refreshes.
- **The web app looks the same for every role.**

## 3. The profile

Name, email address and picture belong to Clerk. A person edits them in Clerk's profile
window, opened from the user menu in the sidebar.

The platform keeps its own copy, made on the person's first request. Later edits reach it
through Clerk's webhooks, so the copy goes stale if
[they are not set up](../../setup/clerk-webhooks.md). Known defect: [removing a name does
not reach the copy](../../BUGS.md#removing-a-name-in-clerk-leaves-it-on-the-platform).

## 4. Deleting an account

An account can be deleted in two ways:

- **In Clerk**: by its owner, in the profile window, or by whoever runs the platform, in
  Clerk's dashboard. The platform erases its data when the `user.deleted` webhook arrives, so
  [the webhook must be set up](../../setup/clerk-webhooks.md). The owner's option also needs
  self-deletion allowed in the Clerk instance; the committed settings do not set it.
- **Through the API** (`DELETE /api/v1/auth/me`). No screen in the web app calls it.

Both run the same erasure, and it cannot be undone. It is meant to remove:

- the sign-in account
- the name, email address and picture on the platform's copy
- the names and messages of the person's conversations
- what the assistant remembered about them

The user record and the conversation records stay with those fields cleared, still linked to
each other. What else stays, and why that is not full anonymisation:
[erasure findings](../../../server/docs/gdpr-erasure-findings.md).

## 5. Open questions

- **Should sign-up assign the `user` role?** It matters as soon as an endpoint requires
  `user`, because every new account would be refused.
- **What should remain after erasure?** See [`TODO.md`](../../TODO.md#decide-what-remains-after-erasure).
