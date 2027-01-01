#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

// Only this sentinel device is available to the isolated test process.
#define TEST_DEVICE ((AudioObjectID)0x7ffffffe)
#define INTERPOSE(replacement, original) \
    __attribute__((used)) static struct { const void *replacement; const void *original; } \
    interpose_##original __attribute__((section("__DATA,__interpose"))) = { (const void *)&replacement, (const void *)&original }

static const char *state_path(void) { return getenv("SPECTRA_STEREO_STATE"); }
static int read_channels(float values[2]) {
    FILE *file = fopen(state_path(), "r");
    if (!file) return 0;
    int count = fscanf(file, "%f %f", &values[0], &values[1]);
    fclose(file);
    return count == 2;
}

static OSStatus test_settable(AudioObjectID object, const AudioObjectPropertyAddress *address, Boolean *settable) {
    if (object != TEST_DEVICE) return kAudioHardwareBadObjectError;
    *settable = address->mSelector == kAudioDevicePropertyVolumeScalar && address->mElement >= 1 && address->mElement <= 2;
    return noErr;
}
INTERPOSE(test_settable, AudioObjectIsPropertySettable);

static OSStatus test_get(AudioObjectID object, const AudioObjectPropertyAddress *address, UInt32 qualifierSize,
                         const void *qualifier, UInt32 *size, void *data) {
    if (object != TEST_DEVICE) return kAudioHardwareBadObjectError;
    if (address->mSelector == kAudioDevicePropertyDeviceUID && *size >= sizeof(CFStringRef)) {
        *(CFStringRef *)data = CFRetain(CFSTR("spectraeq.simulated.stereo"));
        *size = sizeof(CFStringRef);
        return noErr;
    }
    float values[2];
    if (address->mSelector != kAudioDevicePropertyVolumeScalar || address->mElement < 1 || address->mElement > 2 ||
        *size < sizeof(float) || !read_channels(values)) return kAudioHardwareBadObjectError;
    *(float *)data = values[address->mElement - 1];
    *size = sizeof(float);
    return noErr;
}
INTERPOSE(test_get, AudioObjectGetPropertyData);

static OSStatus test_set(AudioObjectID object, const AudioObjectPropertyAddress *address, UInt32 qualifierSize,
                         const void *qualifier, UInt32 size, const void *data) {
    if (object != TEST_DEVICE) return kAudioHardwareBadObjectError;
    float values[2];
    if (address->mSelector != kAudioDevicePropertyVolumeScalar || address->mElement < 1 || address->mElement > 2 ||
        size != sizeof(float) || !read_channels(values)) return kAudioHardwareBadObjectError;
    values[address->mElement - 1] = *(const float *)data;
    FILE *file = fopen(state_path(), "w");
    if (!file) return kAudioHardwareUnspecifiedError;
    int ok = fprintf(file, "%.9g %.9g\n", values[0], values[1]) > 0;
    ok = fclose(file) == 0 && ok;
    if (ok && address->mElement == 1 && getenv("SPECTRA_INTERRUPT_FIRST_WRITE")) _exit(86);
    return ok ? noErr : kAudioHardwareUnspecifiedError;
}
INTERPOSE(test_set, AudioObjectSetPropertyData);
