/**
 * onCall の App Check の強制 (`enforceAppCheck`) を一か所で切り替える値。
 * true の時、App Check のトークンが無い・検証を通らない呼び出しを 401 で断る (正規のアプリからの呼び出しだけを受ける。issue #28)。
 */
export const ENFORCE_APP_CHECK = false;
