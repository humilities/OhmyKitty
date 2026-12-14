import { huks } from '@kit.UniversalKeystoreKit';
import { util } from '@kit.ArkTS';

const MASTER_KEY_ALIAS = 'ohmykitty_huks_aes256_master';
const AAD_BYTES = new Uint8Array([0x4f, 0x68, 0x6d, 0x79, 0x4b, 0x69, 0x74, 0x74, 0x79]); // "OhmyKitty"
const GCM_TAG_LEN = 16;

function base64Encode(bytes: Uint8Array): string {
  const helper = new util.Base64Helper();
  return helper.encodeToStringSync(bytes);
}

function base64Decode(str: string): Uint8Array {
  const helper = new util.Base64Helper();
  return helper.decodeSync(str);
}

function utf8Encode(text: string): Uint8Array {
  const encoder = new util.TextEncoder();
  return encoder.encodeInto(text);
}

function utf8Decode(bytes: Uint8Array): string {
  const decoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

function randomNonce12(): Uint8Array {
  const nonce = new Uint8Array(12);
  for (let i = 0; i < 12; i++) {
    nonce[i] = Math.floor(Math.random() * 256);
  }
  return nonce;
}

/**
 * Hardware-backed secret vault using HarmonyOS HUKS (AES-256-GCM).
 * Ensures SSH private keys (PEM) and passwords are never stored in plaintext.
 */
export class KeyVault {
  private static async ensureMasterKey(): Promise<void> {
    const emptyOpts: huks.HuksOptions = { properties: [] };
    let exists = false;
    try {
      exists = await huks.isKeyItemExist(MASTER_KEY_ALIAS, emptyOpts);
    } catch (_) {
      exists = false;
    }
    if (exists) {
      return;
    }

    const genProps: Array<huks.HuksParam> = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      {
        tag: huks.HuksTag.HUKS_TAG_PURPOSE,
        value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT,
      },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    ];
    await huks.generateKeyItem(MASTER_KEY_ALIAS, { properties: genProps });
  }

  public static async encryptSecret(plaintext: string): Promise<string> {
    if (!plaintext) {
      return '';
    }
    await KeyVault.ensureMasterKey();

    const nonce = randomNonce12();
    const props: Array<huks.HuksParam> = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: AAD_BYTES },
    ];

    const initRes = await huks.initSession(MASTER_KEY_ALIAS, { properties: props });
    const finishRes = await huks.finishSession(initRes.handle, {
      properties: props,
      inData: utf8Encode(plaintext),
    });

    const outBytes = finishRes.outData ?? new Uint8Array(0);
    return `huks:v1:${base64Encode(nonce)}:${base64Encode(outBytes)}`;
  }

  public static async decryptSecret(payload: string): Promise<string> {
    if (!payload) {
      return '';
    }
    if (!payload.startsWith('huks:v1:')) {
      return payload;
    }

    const parts = payload.split(':');
    if (parts.length !== 4) {
      return '';
    }
    const nonce = base64Decode(parts[2]);
    const combined = base64Decode(parts[3]);
    if (combined.length <= GCM_TAG_LEN) {
      return '';
    }

    const cipherText = combined.slice(0, combined.length - GCM_TAG_LEN);
    const aeTag = combined.slice(combined.length - GCM_TAG_LEN);

    const props: Array<huks.HuksParam> = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: AAD_BYTES },
      { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag },
    ];

    const initRes = await huks.initSession(MASTER_KEY_ALIAS, { properties: props });
    const finishRes = await huks.finishSession(initRes.handle, {
      properties: props,
      inData: cipherText,
    });

    return utf8Decode(finishRes.outData ?? new Uint8Array(0));
  }
}
