// Metal-cpp from Apple's Game Porting Toolkit 4.0 beta 4.
// All input references are borrowed from AppKit_Portrait for one encode.
#define NS_PRIVATE_IMPLEMENTATION
#define MTL_PRIVATE_IMPLEMENTATION
#define MTLFX_PRIVATE_IMPLEMENTATION
#include <Foundation/Foundation.hpp>
#include <Metal/Metal.hpp>
#include <MetalFX/MetalFX.hpp>
#include <algorithm>
#include <atomic>
#include <cstdio>

// Measure a sample of command buffers containing the MetalFX pass in either
// orientation. GPU start-to-end here includes the other work in that buffer.
extern "C" void LOPSampleScalerBuffer(void *buffer) {
    static std::atomic<unsigned> count{0};
    if (!buffer || (count.fetch_add(1,std::memory_order_relaxed) % 120)) return;
    auto *command = static_cast<MTL::CommandBuffer *>(buffer);
    command->addCompletedHandler(^(MTL::CommandBuffer *done) {
        double start = done->GPUStartTime(), end = done->GPUEndTime();
        if (done->status() == MTL::CommandBufferStatusCompleted && start > 0 && end >= start)
            std::fprintf(stderr,"LOP GPTK 4.0 beta 4 MetalFX command buffer GPU %.3f ms\n",(end-start)*1000.);
        else if (done->status() == MTL::CommandBufferStatusError)
            std::fprintf(stderr,"LOP GPTK MetalFX command buffer failed\n");
    });
}

// Reuse Unreal's encoder sequence, command queue, and MetalFX fence. The
// scaler's original output has already been restored by the Objective-C shim.
extern "C" bool LOPEncodeFraming(void *temporal, void *buffer, void *pipeline, void *texture) {
    auto *scaler = static_cast<MTLFX::TemporalScaler *>(temporal);
    auto *command = static_cast<MTL::CommandBuffer *>(buffer);
    auto *state = static_cast<MTL::ComputePipelineState *>(pipeline);
    auto *input = static_cast<MTL::Texture *>(texture);
    auto *output = scaler->outputTexture();
    auto *encoder = command->computeCommandEncoder();
    if (!encoder) return false;
    auto *fence = scaler->fence();
    if (fence) encoder->waitForFence(fence);
    encoder->setComputePipelineState(state);
    encoder->setTexture(input,0);
    encoder->setTexture(output,1);
    // Use whole SIMD groups, capped by the compiled pipeline's device limit.
    const auto limit = std::max<NS::UInteger>(1,state->maxTotalThreadsPerThreadgroup());
    const auto x = std::clamp<NS::UInteger>(state->threadExecutionWidth(),1,limit);
    const auto y = std::clamp<NS::UInteger>(128/x,1,limit/x);
    encoder->dispatchThreads(MTL::Size(output->width(),output->height(),1),MTL::Size(x,y,1));
    if (fence) encoder->updateFence(fence);
    encoder->endEncoding();
    static std::atomic_flag announced=ATOMIC_FLAG_INIT;
    if (!announced.test_and_set(std::memory_order_relaxed))
        std::fprintf(stderr,"LOP GPTK 4.0 beta 4 portrait dispatched %lux%lu groups %lux%lu\n",
            (unsigned long)output->width(),(unsigned long)output->height(),(unsigned long)x,(unsigned long)y);
    return true;
}
