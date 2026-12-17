package app.dokdok.reader;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.provider.Settings;
import android.util.Base64;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public final class PushNotifications extends JobService {
    static final String FRIEND_ACCEPTANCE_USER = "app.dokdok.reader.FRIEND_ACCEPTANCE_USER";
    static final String PUSH_USER = "app.dokdok.reader.PUSH_USER";
    static final String PUSH_KIND = "app.dokdok.reader.PUSH_KIND";
    static final String PUSH_TARGET = "app.dokdok.reader.PUSH_TARGET";
    private static final String CHANNEL = "ddokdok_updates";
    private static final int JOB = 820;
    private static final long INTERVAL = 15L * 60 * 1000;
    private static final String ENDPOINT =
            "https://zgsodnnlblfnrbcwatvs.supabase.co/rest/v1/rpc/ddok_device_notifications";
    private static final ExecutorService NETWORK = Executors.newSingleThreadExecutor();
    private Future<?> job;

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences("ddokdok_push", MODE_PRIVATE);
    }

    static boolean allowed(Context context) {
        var manager = context.getSystemService(NotificationManager.class);
        var channel = manager.getNotificationChannel(CHANNEL);
        return (Build.VERSION.SDK_INT < 33 ||
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
                && manager.areNotificationsEnabled()
                && (channel == null || channel.getImportance() != NotificationManager.IMPORTANCE_NONE);
    }

    static Intent settingsIntent(Context context) {
        var manager = context.getSystemService(NotificationManager.class);
        var channel = manager.getNotificationChannel(CHANNEL);
        var intent = manager.areNotificationsEnabled() && channel != null
                && channel.getImportance() == NotificationManager.IMPORTANCE_NONE
                ? new Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
                : new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
        return intent.putExtra(Settings.EXTRA_APP_PACKAGE, context.getPackageName());
    }

    static synchronized String deviceSecret(Context context) {
        var settings = preferences(context);
        String secret = settings.getString("device_secret", "");
        if (!secret.isEmpty()) return secret;
        var bytes = new byte[32];
        new SecureRandom().nextBytes(bytes);
        secret = Base64.encodeToString(bytes, Base64.URL_SAFE | Base64.NO_PADDING | Base64.NO_WRAP);
        settings.edit().putString("device_secret", secret).apply();
        return secret;
    }

    static boolean configure(Context context, String user, String installation, String apiKey, String kinds) {
        boolean enabled = !user.isEmpty() && !kinds.isEmpty();
        if (enabled && !allowed(context)) return false;
        var scheduler = context.getSystemService(JobScheduler.class);
        try {
            if (!enabled) {
                scheduler.cancel(JOB);
            } else if (scheduler.getPendingJob(JOB) == null) {
                var task = new JobInfo.Builder(JOB, new ComponentName(context, PushNotifications.class))
                        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                        .setPersisted(true)
                        .setPeriodic(INTERVAL)
                        .build();
                if (scheduler.schedule(task) != JobScheduler.RESULT_SUCCESS) return false;
            }
        } catch (SecurityException | IllegalArgumentException | IllegalStateException error) {
            Log.w("DdokdokPush", "Could not update the notification job", error);
            if (enabled) return false;
        }
        var settings = preferences(context);
        boolean changedUser = !user.equals(settings.getString("user", ""));
        settings.edit().putString("user", user).putString("installation", installation)
                .putString("apikey", apiKey).putString("kinds", kinds).apply();
        if (changedUser || kinds.isEmpty()) context.getSystemService(NotificationManager.class).cancelAll();
        refresh(context);
        return true;
    }

    static void refresh(Context context) {
        var app = context.getApplicationContext();
        var settings = preferences(app);
        if (allowed(app) && !settings.getString("kinds", "").isEmpty()) NETWORK.execute(() -> collect(app));
    }

    @Override
    public boolean onStartJob(JobParameters parameters) {
        job = NETWORK.submit(() -> {
            boolean done = collect(getApplicationContext());
            if (!Thread.currentThread().isInterrupted()) jobFinished(parameters, !done);
        });
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters parameters) {
        if (job != null) job.cancel(true);
        return true;
    }

    private static boolean collect(Context context) {
        var settings = preferences(context);
        String user = settings.getString("user", ""), id = settings.getString("installation", "");
        String key = settings.getString("apikey", "");
        if (!allowed(context) || user.isEmpty() || id.isEmpty() || key.isEmpty()) return true;
        try {
            var request = new JSONObject().put("p_installation", id).put("p_token", deviceSecret(context));
            var jobs = exchange(key, request).optJSONArray("notifications");
            if (jobs == null) return false;
            var delivered = new JSONArray();
            for (int index = 0; index < jobs.length(); index++) {
                var item = jobs.getJSONObject(index);
                if (Thread.currentThread().isInterrupted() || !allowed(context)
                        || !user.equals(settings.getString("user", ""))) return true;
                String kind = item.getString("kind"), itemId = item.getString("id");
                if (!user.equals(item.optString("user_id"))) continue;
                if (Arrays.asList(settings.getString("kinds", "").split(",")).contains(kind)) {
                    post(context, kind, itemId, user, item.optString("target"));
                    delivered.put(itemId);
                }
            }
            if (delivered.length() > 0) exchange(key, request.put("p_ack", delivered));
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    private static JSONObject exchange(String key, JSONObject body) throws Exception {
        var connection = (HttpURLConnection) new URL(ENDPOINT).openConnection();
        connection.setInstanceFollowRedirects(false);
        connection.setConnectTimeout(8000);
        connection.setReadTimeout(8000);
        connection.setRequestMethod("POST");
        connection.setRequestProperty("apikey", key);
        connection.setRequestProperty("Content-Type", "application/json");
        connection.setDoOutput(true);
        try {
            try (var output = connection.getOutputStream()) {
                output.write(body.toString().getBytes(StandardCharsets.UTF_8));
            }
            try (var reader = new BufferedReader(new InputStreamReader(connection.getInputStream(), StandardCharsets.UTF_8))) {
                var response = new StringBuilder();
                for (String line; (line = reader.readLine()) != null;) response.append(line);
                return new JSONObject(response.toString());
            }
        } finally {
            connection.disconnect();
        }
    }

    private static void post(Context context, String kind, String key, String user, String target) {
        String body;
        switch (kind) {
            case "reading_comment": body = "독서 메이트가 책에 코멘트를 남겼어요."; break;
            case "post_comment": body = "커뮤니티에 새 댓글이 달렸어요."; break;
            case "post_like": body = "누군가 내 글에 좋아요를 눌렀어요."; break;
            case "friend_request": body = "새 친구 신청이 왔어요."; break;
            case "friend_accepted": body = "보낸 친구 신청이 수락됐어요."; break;
            case "book_mate_request": body = "친구에게 함께 읽기 초대가 왔어요."; break;
            case "book_mate_accepted": body = "친구가 함께 읽기 초대를 수락했어요."; break;
            default: return;
        }
        var manager = context.getSystemService(NotificationManager.class);
        var channel = new NotificationChannel(CHANNEL, "똑독 알림", NotificationManager.IMPORTANCE_DEFAULT);
        manager.createNotificationChannel(channel);
        // 알림을 누르면 앱이 종류에 맞는 화면을 열어요. 종류마다 요청 코드를 달리해 정보가 섞이지 않게 해요.
        var launch = new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(PUSH_USER, user).putExtra(PUSH_KIND, kind).putExtra(PUSH_TARGET, target);
        var tap = PendingIntent.getActivity(context, key.hashCode(), launch,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        var notification = new Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(context.getString(R.string.app_name))
                .setContentText(body)
                .setContentIntent(tap)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setAutoCancel(true)
                .build();
        manager.notify(key, 0, notification);
    }
}
