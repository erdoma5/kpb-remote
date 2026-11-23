package app.kpb.remote;

import android.content.Context;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.Handler;

import java.net.Inet4Address;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

final class MacDiscovery implements NsdManager.DiscoveryListener {
    private static final String SERVICE_TYPE = "_kpbremote._tcp.";
    private final NsdManager manager;
    private final Handler ui;
    private final Runnable changed;
    private final Map<String, Mac> found = new LinkedHashMap<>();
    private final ArrayDeque<NsdServiceInfo> pending = new ArrayDeque<>();
    private final Map<String, NsdServiceInfo> announced = new LinkedHashMap<>();
    private boolean resolving;
    private boolean stopped;

    static final class Mac {
        final String name, id, address;

        Mac(String name, String id, String address) {
            this.name = name;
            this.id = id;
            this.address = address;
        }
    }

    MacDiscovery(Context context, Handler ui, Runnable changed) {
        this.manager = context.getSystemService(NsdManager.class);
        this.ui = ui;
        this.changed = changed;
    }

    List<Mac> results() { return new ArrayList<>(found.values()); }

    void start() {
        if (manager != null) manager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, this);
    }

    void stop() {
        stopped = true;
        if (manager == null) return;
        try { manager.stopServiceDiscovery(this); } catch (IllegalArgumentException ignored) { }
    }

    @Override public void onDiscoveryStarted(String serviceType) { }
    @Override public void onDiscoveryStopped(String serviceType) { }
    @Override public void onStartDiscoveryFailed(String serviceType, int code) { ui.post(this::stop); }
    @Override public void onStopDiscoveryFailed(String serviceType, int code) { }

    @Override public void onServiceFound(NsdServiceInfo service) {
        ui.post(() -> {
            if (stopped || announced.putIfAbsent(service.getServiceName(), service) != null) return;
            pending.add(service);
            resolveNext();
        });
    }

    @Override public void onServiceLost(NsdServiceInfo service) {
        ui.post(() -> {
            announced.remove(service.getServiceName());
            if (found.remove(service.getServiceName()) != null) changed.run();
        });
    }

    @SuppressWarnings("deprecation")
    private void resolveNext() {
        if (resolving || stopped) return;
        while (!pending.isEmpty()) {
            NsdServiceInfo candidate = pending.removeFirst();
            if (announced.get(candidate.getServiceName()) != candidate) continue;
            resolving = true;
            manager.resolveService(candidate, new NsdManager.ResolveListener() {
                @Override public void onResolveFailed(NsdServiceInfo ignored, int code) {
                    ui.post(() -> resolved(candidate, null));
                }
                @Override public void onServiceResolved(NsdServiceInfo result) {
                    ui.post(() -> resolved(candidate, result));
                }
            });
            return;
        }
    }

    @SuppressWarnings("deprecation")
    private void resolved(NsdServiceInfo candidate, NsdServiceInfo result) {
        resolving = false;
        if (stopped) return;
        InetAddress address = result == null ? null : result.getHost();
        if (result != null && Build.VERSION.SDK_INT >= 34) {
            for (InetAddress candidateAddress : result.getHostAddresses()) {
                if (candidateAddress instanceof Inet4Address) {
                    address = candidateAddress;
                    break;
                }
            }
        }
        if (result != null && announced.get(candidate.getServiceName()) == candidate && address != null
                && result.getPort() == BridgeClient.PORT) {
            byte[] id = result.getAttributes().get("id");
            byte[] pair = result.getAttributes().get("pair");
            if (id != null && id.length == 36 && pair != null
                    && Integer.toString(QuickPairingClient.PORT).equals(new String(pair, StandardCharsets.US_ASCII))) {
                found.put(candidate.getServiceName(), new Mac(result.getServiceName(),
                        new String(id, StandardCharsets.US_ASCII), address.getHostAddress()));
                changed.run();
            }
        }
        resolveNext();
    }
}
