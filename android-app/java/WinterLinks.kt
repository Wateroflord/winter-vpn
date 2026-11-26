// Winter VPN: ссылки-приглашения. Основано на Tailscale (BSD-3-Clause).

package com.tailscale.ipn

import android.app.Activity
import android.content.Intent
import android.widget.Toast
import com.tailscale.ipn.ui.dataSource.LoginActionsDataSourceImpl

/**
 * Ссылки Winter VPN:
 * - wintervpn://join?key=tskey-auth-... — войти в сеть друга по коду приглашения (один тап из Winter Chat);
 * - wintervpn://open — просто открыть приложение (кнопка в Winter Chat).
 */
object WinterLinks {
  private var lastKey: String? = null

  fun handle(activity: Activity, intent: Intent?) {
    if (intent?.action != Intent.ACTION_VIEW) return
    val uri = intent.data ?: return
    if (uri.scheme != "wintervpn" || uri.host != "join") return
    val key = (uri.getQueryParameter("key") ?: uri.getQueryParameter("code") ?: "").trim()
    val app = activity.applicationContext
    if (!key.startsWith("tskey-")) {
      Toast.makeText(app, "Неверный код приглашения Winter VPN", Toast.LENGTH_LONG).show()
      return
    }
    if (key == lastKey) return
    lastKey = key
    Toast.makeText(app, "Winter VPN: вхожу в сеть друга…", Toast.LENGTH_SHORT).show()
    LoginActionsDataSourceImpl().loginWithAuthKey(App.get().applicationScope, key) { result ->
      activity.runOnUiThread {
        result
            .onSuccess {
              Toast.makeText(app, "Готово! Ты в сети Winter VPN", Toast.LENGTH_LONG).show()
            }
            .onFailure {
              lastKey = null
              Toast.makeText(
                      app,
                      "Не получилось войти по приглашению: ${it.message ?: "ошибка"}",
                      Toast.LENGTH_LONG,
                  )
                  .show()
            }
      }
    }
  }
}
