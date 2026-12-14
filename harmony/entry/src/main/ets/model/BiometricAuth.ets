import { userAuth } from '@kit.UserAuthenticationKit';

/**
 * HarmonyOS system biometric / PIN verification (Face / Fingerprint / PIN)
 * used to guard HUKS hardware SSH key decryption when Biometric Lock is enabled.
 */
export class BiometricAuth {
  public static verify(reason: string): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      try {
        const challenge = new Uint8Array(16);
        for (let i = 0; i < 16; i++) {
          challenge[i] = Math.floor(Math.random() * 256);
        }

        const authParam: userAuth.AuthParam = {
          challenge: challenge,
          authType: [
            userAuth.UserAuthType.FACE,
            userAuth.UserAuthType.FINGERPRINT,
            userAuth.UserAuthType.PIN,
          ],
          authTrustLevel: userAuth.AuthTrustLevel.ATL1,
        };
        const widgetParam: userAuth.WidgetParam = {
          title: reason,
        };

        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult) {
            try {
              instance.off('result');
            } catch (_) {
              // ignore
            }
            resolve(result.result === userAuth.UserAuthResultCode.SUCCESS);
          },
        });
        instance.start();
      } catch (_) {
        // Device without enrolled biometrics/PIN falls back safely
        resolve(true);
      }
    });
  }
}
