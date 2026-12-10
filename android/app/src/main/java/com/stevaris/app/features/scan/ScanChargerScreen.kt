package com.stevaris.app.features.scan

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.util.Size
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.QrCodeScanner
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.accompanist.permissions.ExperimentalPermissionsApi
import com.google.accompanist.permissions.PermissionStatus
import com.google.accompanist.permissions.rememberPermissionState
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.stevaris.app.core.designsystem.StevarisRadius
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton
import java.util.concurrent.Executors

/**
 * Camera or typed charger code. A resolved code opens station detail.
 * Matches `ScanChargerView.swift`, including the mailto report when a code
 * does not resolve.
 */
@OptIn(ExperimentalPermissionsApi::class)
@Composable
fun ScanChargerScreen(
    onBack: () -> Unit,
    onResolved: (String) -> Unit,
    viewModel: ScanChargerViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val cameraPermission = rememberPermissionState(Manifest.permission.CAMERA)
    var manualIdentifier by remember { mutableStateOf("") }
    var handedOff by remember { mutableStateOf(false) }
    val context = LocalContext.current

    LaunchedEffect(Unit) {
        if (cameraPermission.status !is PermissionStatus.Granted) {
            cameraPermission.launchPermissionRequest()
        }
    }
    LaunchedEffect(state) {
        val resolved = state as? ScanChargerViewModel.State.Resolved ?: return@LaunchedEffect
        if (handedOff) return@LaunchedEffect
        handedOff = true
        onResolved(resolved.chargePointIdentifier)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Scan") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg),
        ) {
            if (cameraPermission.status is PermissionStatus.Granted) {
                QrPreview(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(280.dp)
                        .clip(RoundedCornerShape(StevarisRadius.card)),
                    onCode = { code ->
                        manualIdentifier = code
                        viewModel.resolve(code)
                    },
                )
            } else {
                Column(
                    modifier = Modifier.fillMaxWidth().height(280.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Icon(Icons.Filled.QrCodeScanner, contentDescription = null, modifier = Modifier.height(48.dp))
                    Spacer(Modifier.height(StevarisSpacing.sm))
                    val denied = cameraPermission.status is PermissionStatus.Denied
                    Text(
                        if (denied) {
                            "Camera access is off. Enable it in Settings, or enter the code below."
                        } else {
                            "Point your camera at the charger's QR code."
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    if (denied) {
                        TextButton(onClick = {
                            context.startActivity(
                                Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.fromParts("package", context.packageName, null)
                                },
                            )
                        }) { Text("Open Settings") }
                    }
                }
            }

            Spacer(Modifier.height(StevarisSpacing.md))
            when (val current = state) {
                ScanChargerViewModel.State.Idle, is ScanChargerViewModel.State.Resolved -> Unit
                ScanChargerViewModel.State.Resolving -> {
                    CircularProgressIndicator()
                    Text("Looking up charger…", style = MaterialTheme.typography.bodySmall)
                }
                is ScanChargerViewModel.State.InvalidFormat -> Text(
                    "\"${current.value}\" doesn't look like a Stevaris charger code.",
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall,
                )
                is ScanChargerViewModel.State.NotFound -> Text(
                    "We couldn't find a charger matching \"${current.identifier}\".",
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall,
                )
            }

            Spacer(Modifier.height(StevarisSpacing.md))
            OutlinedTextField(
                value = manualIdentifier,
                onValueChange = { manualIdentifier = it.uppercase() },
                label = { Text("Charger code (e.g. STV_CP1P)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            PrimaryButton(
                text = "Look up charger",
                onClick = { viewModel.resolve(manualIdentifier) },
                enabled = manualIdentifier.isNotBlank(),
            )
            if (state is ScanChargerViewModel.State.InvalidFormat || state is ScanChargerViewModel.State.NotFound) {
                TextButton(onClick = {
                    val code = manualIdentifier.ifBlank { "unreadable/no code" }
                    val body = "Charger code: $code\n\nWhat's wrong with it: "
                    val uri = Uri.parse(
                        "mailto:support@stevaris.app?subject=${Uri.encode("Charger QR code issue")}&body=${Uri.encode(body)}",
                    )
                    context.startActivity(Intent(Intent.ACTION_SENDTO, uri))
                }) { Text("Report this code") }
            }
        }
    }
}

@Composable
private fun QrPreview(modifier: Modifier, onCode: (String) -> Unit) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val previewView = remember { PreviewView(context) }
    val onCodeState = androidx.compose.runtime.rememberUpdatedState(onCode)

    AndroidView(factory = { previewView }, modifier = modifier)

    DisposableEffect(lifecycleOwner) {
        val executor = Executors.newSingleThreadExecutor()
        val cameraProviderFuture = ProcessCameraProvider.getInstance(context)
        val scanner = BarcodeScanning.getClient()
        cameraProviderFuture.addListener({
            val cameraProvider = cameraProviderFuture.get()
            val preview = Preview.Builder().build().also {
                it.setSurfaceProvider(previewView.surfaceProvider)
            }
            val analysis = ImageAnalysis.Builder()
                .setResolutionSelector(
                    ResolutionSelector.Builder()
                        .setResolutionStrategy(
                            ResolutionStrategy(
                                Size(1280, 720),
                                ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                            ),
                        )
                        .build(),
                )
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .build()
            analysis.setAnalyzer(executor) { imageProxy ->
                val media = imageProxy.image
                if (media == null) {
                    imageProxy.close()
                    return@setAnalyzer
                }
                val input = InputImage.fromMediaImage(media, imageProxy.imageInfo.rotationDegrees)
                scanner.process(input)
                    .addOnSuccessListener { barcodes ->
                        val value = barcodes.firstOrNull { it.format == Barcode.FORMAT_QR_CODE }?.rawValue
                            ?: barcodes.firstOrNull()?.rawValue
                        if (value != null) onCodeState.value(value)
                    }
                    .addOnCompleteListener { imageProxy.close() }
            }
            runCatching {
                cameraProvider.unbindAll()
                cameraProvider.bindToLifecycle(
                    lifecycleOwner,
                    CameraSelector.DEFAULT_BACK_CAMERA,
                    preview,
                    analysis,
                )
            }
        }, ContextCompat.getMainExecutor(context))
        onDispose {
            runCatching {
                if (cameraProviderFuture.isDone) cameraProviderFuture.get().unbindAll()
            }
            scanner.close()
            executor.shutdown()
        }
    }
}
