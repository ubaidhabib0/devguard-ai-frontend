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
