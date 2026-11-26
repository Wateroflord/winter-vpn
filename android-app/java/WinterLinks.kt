// Winter VPN: ссылки-приглашения. Основано на Tailscale (BSD-3-Clause).

package com.tailscale.ipn

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.widget.Toast
import com.tailscale.ipn.ui.dataSource.LoginActionsDataSourceImpl
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Ссылки Winter VPN:
 * - wintervpn://join?key=tskey-auth-...&chat=100.x.x.x:8090&code=SNOW-... — войти в сеть друга
 *   одним тапом, а затем сразу открыть Winter Chat с вписанным адресом сервера и кодом
 *   регистрации (такую ссылку делает панель сервера Winter Chat);
 * - wintervpn://join?key=... — только войти в сеть;
 * - wintervpn://open — просто открыть приложение (кнопка в Winter Chat);
 * - wintervpn://connect — включить VPN без окна (AutomationActivity).
 */
object WinterLinks {
  private var lastKey: String? = null

  fun handle(activity: Activity, intent: Intent?) {
    if (intent?.action != Intent.ACTION_VIEW) return
    val uri = intent.data ?: return
    if (uri.scheme != "wintervpn" || uri.host != "join") return
    val hasKey = uri.getQueryParameter("key") != null
    val key = (uri.getQueryParameter("key") ?: uri.getQueryParameter("code") ?: "").trim()
    val app = activity.applicationContext
    if (!key.startsWith("tskey-")) {
      Toast.makeText(app, "Неверный код приглашения Winter VPN", Toast.LENGTH_LONG).show()
      return
    }
    val chat = chatLink(uri.getQueryParameter("chat"), if (hasKey) uri.getQueryParameter("code") else null)
    if (key == lastKey) return
    lastKey = key
    Toast.makeText(app, "Winter VPN: вхожу в сеть друга…", Toast.LENGTH_SHORT).show()
    LoginActionsDataSourceImpl().loginWithAuthKey(App.get().applicationScope, key) { result ->
      activity.runOnUiThread {
        result
            .onSuccess {
              Toast.makeText(app, "Готово! Ты в сети Winter VPN", Toast.LENGTH_LONG).show()
              if (chat != null) openChatWhenReady(activity, chat)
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

  private fun chatLink(chat: String?, code: String?): Uri? {
    val server = chat?.trim().orEmpty()
    if (server.isEmpty()) return null
    val b = Uri.Builder().scheme("winterchat").authority("join").appendQueryParameter("server", server)
    if (!code.isNullOrBlank()) b.appendQueryParameter("code", code.trim())
    return b.build()
  }

  /** Ждём, пока Android разрешит VPN (окно «Запрос на подключение») и сеть поднимется, потом открываем чат. */
  private fun openChatWhenReady(activity: Activity, chat: Uri) {
    val app = activity.applicationContext
    App.get().applicationScope.launch {
      repeat(120) {
        if (VpnService.prepare(app) == null) {
          delay(2500)
          activity.runOnUiThread { openChat(activity, chat) }
          return@launch
        }
        delay(1000)
      }
    }
  }

  private fun openChat(activity: Activity, chat: Uri) {
    try {
      activity.startActivity(Intent(Intent.ACTION_VIEW, chat).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    } catch (e: ActivityNotFoundException) {
      Toast.makeText(
              activity.applicationContext,
              "Поставь Winter Chat через Winter Hub. Адрес сервера: ${chat.getQueryParameter("server")}" +
                  (chat.getQueryParameter("code")?.let { ", код регистрации: $it" } ?: ""),
              Toast.LENGTH_LONG,
          )
          .show()
    } catch (e: Exception) {
      Toast.makeText(activity.applicationContext, "Не получилось открыть Winter Chat", Toast.LENGTH_LONG).show()
    }
  }
}
