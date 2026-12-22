import { test, expect, type Route } from "@playwright/test";

const user = {id:"fixture",name:"Identity fixture",email:"fixture@example.test",subscription_tier:"free",scans_used:0,scan_limit:10,quota_resets_at:"2027-01-01T00:00:00Z",pro_until:null,billing_customer:false};
const json = (route:Route, data:unknown, status=200) => route.fulfill({status,json:data});

test("MFA challenge requires a code before a web session starts", async ({page}) => {
  let authenticated=false;
  let attempts=0;
  await page.route("**/api/v1/**", async route => {
    const path=new URL(route.request().url()).pathname;
    if (path.endsWith("/auth/me")) return json(route,authenticated?user:{detail:"Sign in"},authenticated?200:401);
    if (path.endsWith("/auth/session/login")) {
      attempts++;
      const body=route.request().postDataJSON();
      if (attempts===1) {
        expect(body.mfa_code).toBeUndefined();
        return json(route,{detail:"Enter your authenticator or unused backup code."},428);
      }
      expect(body.mfa_code).toBe("123456");
      authenticated=true;
      return json(route,user);
    }
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/");
  await page.getByRole("button",{name:"Sign in",exact:true}).first().click();
  const dialog=page.getByRole("dialog");
  await dialog.getByLabel("Email address").fill(user.email);
  await dialog.getByLabel("Password",{exact:true}).fill("fixture-password");
  await dialog.getByRole("button",{name:"Sign in",exact:true}).click();
  await expect(dialog.getByLabel("Authenticator or backup code")).toBeVisible();
  await expect(page.locator(".user-name")).toHaveCount(0);
  await dialog.getByLabel("Authenticator or backup code").fill("123456");
  await dialog.getByRole("button",{name:"Sign in",exact:true}).click();
  await expect(page.locator(".user-name")).toHaveText(user.name);
  expect(attempts).toBe(2);
});

test("account verification and MFA enrollment display codes once and sign out", async ({page}) => {
  let verified=false;
  let signedIn=true;
  const codes=Array.from({length:8},(_,i)=>`fixture-backup-code-${i}`);
  await page.route("**/api/v1/**", async route=>{
    const path=new URL(route.request().url()).pathname;
    if(path.endsWith("/auth/me")) return json(route,signedIn?user:{detail:"Sign in"},signedIn?200:401);
    if(path.endsWith("/auth/identity")) return json(route,{email_verified:verified,email_verification_available:true,mfa_enabled:false,mfa_enrollment_available:true,backup_codes_remaining:0});
    if(path.endsWith("/auth/closure-request")) return json(route,{status:"none"});
    if(path.endsWith("/auth/email/start")) return json(route,{status:"accepted"},202);
    if(path.endsWith("/auth/email/finish")) {
      expect(route.request().postDataJSON().code).toBe("a".repeat(43));
      verified=true;return route.fulfill({status:204});
    }
    if(path.endsWith("/auth/mfa/start")) {
      expect(route.request().postDataJSON().current_password).toBe("fixture-password");
      return json(route,{secret:"FIXTURESETUPKEY"});
    }
    if(path.endsWith("/auth/mfa/confirm")) {
      expect(route.request().postDataJSON()).toEqual({current_password:"fixture-password",code:"123456"});
      signedIn=false;return json(route,{backup_codes:codes});
    }
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/#account");
  await expect(page.getByRole("heading",{name:"Account security"})).toBeVisible();
  await page.getByRole("button",{name:"Send verification code"}).click();
  await page.getByLabel("Email verification code").fill("a".repeat(43));
  await page.getByRole("button",{name:"Verify email",exact:true}).click();
  await expect(page.locator("section").filter({has:page.getByRole("heading",{name:"Email verification"})}).getByText("Email verified",{exact:true})).toBeVisible();
  const mfa=page.locator("section").filter({has:page.getByRole("heading",{name:"Two-factor authentication"})});
  await mfa.getByLabel("Current password",{exact:true}).fill("fixture-password");
  await mfa.getByRole("button",{name:"Set up authenticator"}).click();
  await expect(mfa.getByText("FIXTURESETUPKEY")).toBeVisible();
  await mfa.getByLabel("Six-digit authenticator code").fill("123456");
  await mfa.getByRole("button",{name:"Enable authenticator"}).click();
  const dialog=page.getByRole("dialog");
  await expect(dialog.getByRole("heading",{name:"Save your backup codes"})).toBeVisible();
  await expect(dialog.locator("pre")).toHaveText(codes.join("\n"));
  await dialog.getByRole("button",{name:"Done — sign in again"}).click();
  await expect(page.getByRole("dialog").getByRole("heading",{name:"Sign in to DevGuard"})).toBeVisible();
  await expect(page.getByText(codes[0],{exact:true})).toHaveCount(0);
});

test("password recovery validates confirmation and returns to sign-in without retaining the code", async ({page}) => {
  let finished=0;
  await page.route("**/api/v1/**", async route => {
    const path=new URL(route.request().url()).pathname;
    if(path.endsWith("/auth/me")) return json(route,{detail:"Sign in"},401);
    if(path.endsWith("/auth/password/recovery/start")) {
      expect(route.request().postDataJSON()).toEqual({email:user.email});
      return json(route,{status:"accepted"},202);
    }
    if(path.endsWith("/auth/password/recovery/finish")) {
      finished++;
      expect(route.request().postDataJSON()).toEqual({email:user.email,code:"r".repeat(43),new_password:"replacement-fixture-password"});
      return route.fulfill({status:204});
    }
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/");
  await page.getByRole("button",{name:"Sign in",exact:true}).first().click();
  const dialog=page.getByRole("dialog");
  await dialog.getByRole("button",{name:"Forgot password?"}).click();
  const email=dialog.getByLabel("Email address");
  await email.fill(user.email);
  await email.press("Tab");
  await expect(dialog.getByRole("button",{name:"Request recovery code"})).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(dialog.getByRole("status")).toContainText("If eligible");
  await dialog.getByLabel("Recovery code").fill("r".repeat(43));
  await dialog.getByLabel("New password",{exact:true}).fill("replacement-fixture-password");
  await dialog.getByLabel("Confirm new password").fill("different-fixture-password");
  await dialog.getByRole("button",{name:"Reset password"}).click();
  await expect(dialog.getByText("Passwords must match.")).toBeVisible();
  expect(finished).toBe(0);
  await dialog.getByLabel("Confirm new password").fill("replacement-fixture-password");
  await dialog.getByRole("button",{name:"Reset password"}).click();
  await expect(dialog.getByRole("heading",{name:"Sign in to DevGuard"})).toBeVisible();
  await expect(dialog.getByRole("status")).toContainText("Password reset");
  await expect(dialog.getByLabel("Recovery code")).toHaveCount(0);
  await expect(dialog.getByLabel("Password",{exact:true})).toHaveValue("");
  expect(finished).toBe(1);
});

test("reviewed closure can be requested and withdrawn without calling checkout or deletion", async ({page}) => {
  let status="none";
  const actions:string[]=[];
  await page.route("**/api/v1/**", async route => {
    const request=route.request(), path=new URL(request.url()).pathname;
    if(path.endsWith("/auth/me")) return json(route,user);
    if(path.endsWith("/auth/identity")) return json(route,{email_verified:true,email_verification_available:false,mfa_enabled:false,mfa_enrollment_available:false,backup_codes_remaining:0});
    if(path.endsWith("/auth/closure-request")) {
      if(request.method()==="POST") {
        const body=request.postDataJSON();
        expect(body.current_password).toBe("fixture-current-password");
        actions.push(body.confirmation);
        expect(body.confirmation).toBe(status==="none"?"REQUEST":"WITHDRAW");
        status=status==="none"?"pending":"withdrawn";
      }
      return json(route,{status});
    }
    expect(/\/auth\/delete-account$|\/billing\/(checkout|cancel)$/.test(path)).toBe(false);
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/#account");
  const closure=page.locator("section").filter({has:page.getByRole("heading",{name:"Account closure"})});
  await expect(closure.getByText("Request status: none")).toBeVisible();
  await closure.getByLabel("Current password",{exact:true}).fill("fixture-current-password");
  await closure.getByLabel("Type REQUEST").fill("REQUEST");
  await closure.getByRole("button",{name:"Request reviewed closure"}).click();
  await expect(closure.getByText("Request status: pending")).toBeVisible();
  await closure.getByLabel("Current password",{exact:true}).fill("fixture-current-password");
  await closure.getByLabel("Type WITHDRAW").fill("WITHDRAW");
  await closure.getByRole("button",{name:"Withdraw closure request"}).click();
  await expect(closure.getByText("Request status: withdrawn")).toBeVisible();
  expect(actions).toEqual(["REQUEST","WITHDRAW"]);
});

test("password change validates confirmation, posts only required fields and clears the session", async ({page}) => {
  let signedIn=true, attempts=0;
  await page.route("**/api/v1/**", async route => {
    const path=new URL(route.request().url()).pathname;
    if(path.endsWith("/auth/me")) return json(route,signedIn?user:{detail:"Sign in"},signedIn?200:401);
    if(path.endsWith("/auth/identity")) return json(route,{email_verified:true,email_verification_available:false,mfa_enabled:false,mfa_enrollment_available:false,backup_codes_remaining:0});
    if(path.endsWith("/auth/closure-request")) return json(route,{status:"none"});
    if(path.endsWith("/auth/password")) {
      attempts++;
      expect(route.request().postDataJSON()).toEqual({current_password:"fixture-current-password",new_password:"replacement-fixture-password"});
      signedIn=false;
      return route.fulfill({status:204});
    }
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/#account");
  const form=page.locator("section").filter({has:page.getByRole("heading",{name:"Change password"})});
  await form.getByLabel("Current password",{exact:true}).fill("fixture-current-password");
  await form.getByLabel("New password",{exact:true}).fill("replacement-fixture-password");
  await form.getByLabel("Confirm new password").fill("different-fixture-password");
  await form.getByRole("button",{name:"Change password"}).click();
  await expect(page.getByRole("alert").filter({hasText:"Passwords must match."})).toBeVisible();
  expect(attempts).toBe(0);
  await form.getByLabel("Confirm new password").fill("replacement-fixture-password");
  await form.getByRole("button",{name:"Change password"}).click();
  await expect(page.getByRole("dialog").getByRole("heading",{name:"Sign in to DevGuard"})).toBeVisible();
  // The public sign-in gate retains the route heading. The protected
  // account forms, profile identity and password inputs must be unmounted.
  await expect(page.locator(".identity-grid")).toHaveCount(0);
  await expect(page.locator(".user-name")).toHaveCount(0);
  await expect(page.locator("main input[type=password]")).toHaveCount(0);
  await expect(page.locator("main .gate")).toContainText("Sign in");
  expect(attempts).toBe(1);
});

test("account security responds to narrow screens and exposes labeled keyboard controls", async ({page}) => {
  await page.setViewportSize({width:390,height:844});
  await page.emulateMedia({reducedMotion:"reduce"});
  await page.route("**/api/v1/**", async route => {
    const path=new URL(route.request().url()).pathname;
    if(path.endsWith("/auth/me")) return json(route,user);
    if(path.endsWith("/auth/identity")) return json(route,{email_verified:false,email_verification_available:true,mfa_enabled:true,mfa_enrollment_available:true,backup_codes_remaining:5});
    if(path.endsWith("/auth/closure-request")) return json(route,{status:"none"});
    return json(route,{detail:"Not configured"},503);
  });
  await page.goto("/#account");
  const mfa=page.locator("section").filter({has:page.getByRole("heading",{name:"Two-factor authentication"})});
  await expect(mfa.getByText("Unused backup codes: 5")).toBeVisible();
  const password=mfa.getByLabel("Current password",{exact:true});
  await password.focus();
  await expect(password).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(mfa.getByLabel("Authenticator or backup code")).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(mfa.getByRole("button",{name:"Disable authenticator"})).toBeFocused();
  for (const width of [390,320]) {
    await page.setViewportSize({width,height:844});
    await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth)).toBe(true);
    const panels=page.locator(".identity-grid > section");
    const first=await panels.nth(0).boundingBox(),second=await panels.nth(1).boundingBox();
    expect(first && second && second.y>=first.y+first.height).toBeTruthy();
  }
});
