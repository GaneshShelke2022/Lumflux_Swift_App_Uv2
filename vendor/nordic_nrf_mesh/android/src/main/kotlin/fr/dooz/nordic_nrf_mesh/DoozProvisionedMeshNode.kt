package fr.dooz.nordic_nrf_mesh

import android.annotation.SuppressLint
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import no.nordicsemi.android.mesh.transport.ProvisionedMeshNode

class DoozProvisionedMeshNode(binaryMessenger: BinaryMessenger, var meshNode: ProvisionedMeshNode): MethodChannel.MethodCallHandler {
    init {
        MethodChannel(binaryMessenger, "$namespace/provisioned_mesh_node/${meshNode.uuid}/methods").setMethodCallHandler(this)
    }

    @SuppressLint("RestrictedApi")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "nodeName" -> {
                val nodeName = call.argument<String>("name")!!
                meshNode.nodeName = nodeName
                result.success(null)
            }
            "name" -> {
                result.success(meshNode.nodeName)
            }
            "elementAt" -> {
                // KIPL 0.13.0+kipl1: this branch never replied, so a Dart call hung forever. Not supported.
                result.notImplemented()
            }
            "elements" -> {
                result.success(meshNode.elements.map { element ->
                    mapOf(
                            "key" to element.key,
                            "address" to element.value.elementAddress,
                            "name" to element.value.name,
                            "locationDescriptor" to element.value.locationDescriptor,
                            "models" to element.value.meshModels.map {
                                mapOf(
                                        "key" to it.key,
                                        "modelId" to it.value.modelId,
                                        "subscribedAddresses" to it.value.subscribedAddresses,
                                        "boundAppKey" to it.value.boundAppKeyIndexes,
                                        // KIPL 0.13.0+kipl1 (C-11): where this model publishes, 0 = nowhere
                                        "publishAddress" to (it.value.publicationSettings?.publishAddress ?: 0)
                                )
                            }
                    )
                })
            }
            "compositionHeader" -> {
                // KIPL 0.13.0+kipl1 (C-11): Composition Data page 0 header as stored by the library;
                // the identifiers are null until the composition has been received
                result.success(mapOf(
                        "cid" to meshNode.companyIdentifier,
                        "pid" to meshNode.productIdentifier,
                        "vid" to meshNode.versionIdentifier,
                        "crpl" to meshNode.crpl,
                        "elementCount" to meshNode.elements.size
                ))
            }
            "unicastAddress" -> {
                result.success(meshNode.unicastAddress)
            }
            else -> {
                result.notImplemented()
            }
        }
    }
}