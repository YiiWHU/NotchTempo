#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <mach/mach.h>
#import <unistd.h>

#if defined(__arm64__)
// These read-only Apple telemetry interfaces are optional on systems without CPU Stats.
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t) CF_RETURNS_RETAINED;
extern CFTypeRef IOReportCreateSubscription(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef) CF_RETURNS_RETAINED;
extern CFDictionaryRef IOReportCreateSamples(CFTypeRef, CFMutableDictionaryRef, CFTypeRef) CF_RETURNS_RETAINED;
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef, CFDictionaryRef, CFTypeRef) CF_RETURNS_RETAINED;
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef);
extern int32_t IOReportStateGetCount(CFDictionaryRef);
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef, int32_t);
extern int64_t IOReportStateGetResidency(CFDictionaryRef, int32_t);

static NSDictionary *frequencyTables(void) {
    io_service_t manager = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("pmgr"));
    if (!manager) return @{};
    CFMutableDictionaryRef raw = NULL;
    kern_return_t result = IORegistryEntryCreateCFProperties(manager, &raw, kCFAllocatorDefault, 0);
    IOObjectRelease(manager);
    NSDictionary *properties = CFBridgingRelease(raw);
    if (result != KERN_SUCCESS) return @{};

    NSMutableDictionary *tables = [NSMutableDictionary dictionary];
    for (NSString *name in properties) {
        if (![name hasPrefix:@"voltage-states"] || ![name hasSuffix:@"-sram"]) continue;
        NSData *data = properties[name];
        if (![data isKindOfClass:NSData.class] || data.length % 8 != 0) continue;
        NSMutableArray *frequencies = [NSMutableArray array];
        for (NSUInteger offset = 0; offset < data.length; offset += 8) {
            uint32_t rawFrequency = 0;
            [data getBytes:&rawFrequency range:NSMakeRange(offset, sizeof(rawFrequency))];
            uint32_t frequency = CFSwapInt32LittleToHost(rawFrequency);
            if (frequency == 0) continue;
            double mhz = frequency >= 100000000 ? frequency / 1000000.0 : frequency / 1000.0;
            [frequencies addObject:@(mhz)];
        }
        if ([frequencies.lastObject doubleValue] >= 2000) tables[name] = frequencies;
    }
    return tables;
}

static NSArray *matchingTable(NSDictionary *tables, NSString *tier, NSUInteger stateCount) {
    NSArray *knownKeys = [tier isEqualToString:@"E"] ? @[@"voltage-states1-sram"] :
        [tier isEqualToString:@"P"] ? @[@"voltage-states5-sram", @"voltage-states13-sram"] : @[];
    NSMutableSet *candidates = [NSMutableSet set];
    for (NSString *key in knownKeys) {
        NSArray *table = tables[key];
        if (table.count == stateCount) [candidates addObject:table];
    }
    if (candidates.count > 0) return candidates.count == 1 ? candidates.anyObject : nil;
    for (NSArray *table in tables.allValues) {
        if (table.count == stateCount) [candidates addObject:table];
    }
    return candidates.count == 1 ? candidates.anyObject : nil;
}

static NSDictionary *readCoreReport(NSDictionary *delta, NSDictionary *tables) {
    NSMutableArray *cores = [NSMutableArray array];
    NSMutableDictionary *frequencySums = [NSMutableDictionary dictionary];
    NSMutableDictionary *activeSums = [NSMutableDictionary dictionary];
    NSMutableSet *unknownTiers = [NSMutableSet set];
    double activeTotal = 0, timeTotal = 0;

    for (NSDictionary *record in delta[@"IOReportChannels"]) {
        CFDictionaryRef channel = (__bridge CFDictionaryRef)record;
        NSString *name = (__bridge NSString *)IOReportChannelGetChannelName(channel);
        if (!name.length || IOReportStateGetCount(channel) <= 0) continue;
        NSString *tier = @"";
        if ([name containsString:@"ECPU"]) tier = @"E";
        else if ([name containsString:@"PCPU"]) tier = @"P";
        else if ([name containsString:@"SCPU"]) tier = @"S";

        NSMutableDictionary *residencies = [NSMutableDictionary dictionary];
        double total = 0, active = 0;
        for (int32_t index = 0; index < IOReportStateGetCount(channel); index++) {
            NSString *state = (__bridge NSString *)IOReportStateGetNameForIndex(channel, index);
            int64_t residency = IOReportStateGetResidency(channel, index);
            if (!state || residency < 0) continue;
            total += (double)residency;
            if ([state isEqualToString:@"IDLE"] || [state isEqualToString:@"DOWN"] || [state isEqualToString:@"OFF"]) continue;
            active += (double)residency;
            int level = 0, performance = 0;
            char extra;
            if (sscanf(state.UTF8String, "V%dP%d%c", &level, &performance, &extra) == 2 && level >= 0) {
                residencies[@(level)] = @(residency);
            }
        }
        NSArray *frequencies = matchingTable(tables, tier, residencies.count);
        double weighted = 0, mapped = 0;
        for (NSUInteger level = 0; level < frequencies.count; level++) {
            NSNumber *duration = residencies[@(level)];
            if (!duration) break;
            const double ticks = duration.doubleValue;
            weighted += ticks * [frequencies[level] doubleValue];
            mapped += ticks;
        }
        BOOL validFrequency = frequencies && mapped == active;
        if (!validFrequency) [unknownTiers addObject:tier];
        frequencySums[tier] = @([frequencySums[tier] doubleValue] + weighted);
        activeSums[tier] = @([activeSums[tier] doubleValue] + active);
        activeTotal += active;
        timeTotal += total;
        [cores addObject:@{
            @"id": name, @"tier": tier,
            @"percent": total > 0 ? @(100.0 * active / total) : NSNull.null,
            @"mhz": validFrequency && active > 0 ? @(weighted / active) : NSNull.null
        }];
    }
    if (!timeTotal) return nil;

    NSArray *ordered = [cores sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"id"] compare:b[@"id"] options:NSNumericSearch];
    }];
    NSMutableArray *tiers = [NSMutableArray array];
    for (NSString *tier in [activeSums.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        const double active = [activeSums[tier] doubleValue];
        BOOL known = ![unknownTiers containsObject:tier];
        [tiers addObject:@{
            @"tier": tier, @"mhz": known && active > 0 ? @([frequencySums[tier] doubleValue] / active) : NSNull.null,
            @"idle": @(known && active == 0), @"contribution": @(100.0 * active / timeTotal)
        }];
    }
    return @{@"percent": @(100.0 * activeTotal / timeTotal), @"cores": ordered, @"tiers": tiers};
}
#endif

static NSDictionary *machCoreSample(const processor_cpu_load_info_data_t *before,
                                    const processor_cpu_load_info_data_t *after, natural_t count) {
    NSMutableArray *cores = [NSMutableArray arrayWithCapacity:count];
    uint64_t cpuTotal = 0, cpuActive = 0;
    for (natural_t core = 0; core < count; core++) {
        uint64_t total = 0;
        const uint32_t idle = after[core].cpu_ticks[CPU_STATE_IDLE] - before[core].cpu_ticks[CPU_STATE_IDLE];
        for (unsigned state = 0; state < CPU_STATE_MAX; state++) {
            const uint32_t elapsed = after[core].cpu_ticks[state] - before[core].cpu_ticks[state];
            total += elapsed;
        }
        cpuTotal += total;
        cpuActive += total - idle;
        [cores addObject:@{
            @"id": [NSString stringWithFormat:@"CPU %u", core + 1],
            @"percent": total ? @(100.0 * (total - idle) / total) : NSNull.null
        }];
    }
    return @{@"percent": cpuTotal ? @(100.0 * cpuActive / cpuTotal) : NSNull.null,
             @"cores": cores, @"tiers": @[]};
}

static NSDictionary *cpuSample(mach_port_t host) {
    processor_info_array_t before = NULL, after = NULL;
    natural_t beforeCPUs = 0, afterCPUs = 0;
    mach_msg_type_number_t beforeSize = 0, afterSize = 0;
#if defined(__arm64__)
    NSDictionary *available = CFBridgingRelease(IOReportCopyChannelsInGroup(CFSTR("CPU Stats"),
        CFSTR("CPU Core Performance States"), 0, 0, 0));
    NSMutableDictionary *requested = [available mutableCopy];
    CFMutableDictionaryRef selectedRaw = NULL;
    id session = requested ? CFBridgingRelease(IOReportCreateSubscription(NULL,
        (__bridge CFMutableDictionaryRef)requested, &selectedRaw, 0, NULL)) : nil;
    NSMutableDictionary *selected = CFBridgingRelease(selectedRaw);
    NSDictionary *start = session && selected ? CFBridgingRelease(IOReportCreateSamples(
        (__bridge CFTypeRef)session, (__bridge CFMutableDictionaryRef)selected, NULL)) : nil;
#endif
    const kern_return_t startStatus = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO,
        &beforeCPUs, &before, &beforeSize);
    usleep(350000);
    const kern_return_t endStatus = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO,
        &afterCPUs, &after, &afterSize);
#if defined(__arm64__)
    NSDictionary *end = start ? CFBridgingRelease(IOReportCreateSamples(
        (__bridge CFTypeRef)session, (__bridge CFMutableDictionaryRef)selected, NULL)) : nil;
#endif

    NSDictionary *sample = @{};
    if (startStatus == KERN_SUCCESS && endStatus == KERN_SUCCESS && beforeCPUs == afterCPUs &&
        beforeSize / CPU_STATE_MAX >= beforeCPUs && afterSize / CPU_STATE_MAX >= afterCPUs) {
        sample = machCoreSample((const processor_cpu_load_info_data_t *)before,
                                (const processor_cpu_load_info_data_t *)after, beforeCPUs);
    }
    if (before) vm_deallocate(mach_task_self(), (vm_address_t)before, (vm_size_t)beforeSize * sizeof(integer_t));
    if (after) vm_deallocate(mach_task_self(), (vm_address_t)after, (vm_size_t)afterSize * sizeof(integer_t));

#if defined(__arm64__)
    if (end) {
        NSDictionary *delta = CFBridgingRelease(IOReportCreateSamplesDelta(
            (__bridge CFDictionaryRef)start, (__bridge CFDictionaryRef)end, NULL));
        NSDictionary *stats = readCoreReport(delta, frequencyTables());
        NSUInteger reported = [stats[@"cores"] count];
        if (reported && (!afterCPUs || reported == afterCPUs)) return stats;
    }
#endif
    return sample;
}

static id memoryUsage(mach_port_t host, uint64_t physicalMemory) {
    vm_statistics64_data_t stats = {0};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (!physicalMemory || host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&stats, &count) != KERN_SUCCESS) {
        return NSNull.null;
    }

    uint64_t appPages = stats.internal_page_count > stats.purgeable_count
        ? stats.internal_page_count - stats.purgeable_count : 0;
    uint64_t used = (appPages + stats.wire_count + stats.compressor_page_count) * vm_kernel_page_size;
    return @{@"usedBytes": @(MIN(used, physicalMemory)), @"totalBytes": @(physicalMemory)};
}

static int64_t signedBatteryCurrent(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    int64_t milliamps = [value longLongValue];
    // The registry may expose the signed 32-bit current as an unsigned number.
    return milliamps > INT32_MAX && milliamps <= UINT32_MAX ? milliamps - (INT64_C(1) << 32) : milliamps;
}

static id powerFromBatteryProperties(NSDictionary *properties) {
    if (![properties[@"ExternalConnected"] isKindOfClass:NSNumber.class]) return NSNull.null;

    if ([properties[@"ExternalConnected"] boolValue]) {
        NSDictionary *telemetry = properties[@"PowerTelemetryData"];
        NSNumber *load = [telemetry isKindOfClass:NSDictionary.class] ? telemetry[@"SystemLoad"] : nil;
        if ([load isKindOfClass:NSNumber.class] && load.longLongValue > 0) {
            return @{@"watts": @(load.doubleValue / 1000.0), @"source": @"system"};
        }
        return NSNull.null;
    }

    int64_t current = signedBatteryCurrent(properties[@"InstantAmperage"]);
    if (current >= 0) current = signedBatteryCurrent(properties[@"Amperage"]);
    NSNumber *voltage = properties[@"Voltage"];
    if ([voltage isKindOfClass:NSNumber.class] && current < 0 && voltage.doubleValue > 0) {
        return @{@"watts": @(-(double)current * voltage.doubleValue / 1000000.0),
                 @"source": @"battery"};
    }
    return NSNull.null;
}

static id powerUsage(void) {
    io_service_t battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!battery) return NSNull.null;

    CFMutableDictionaryRef raw = NULL;
    kern_return_t result = IORegistryEntryCreateCFProperties(battery, &raw, kCFAllocatorDefault, 0);
    IOObjectRelease(battery);
    NSDictionary *properties = CFBridgingRelease(raw);
    return result == KERN_SUCCESS ? powerFromBatteryProperties(properties) : NSNull.null;
}

int main(void) {
    @autoreleasepool {
        mach_port_t host = mach_host_self();
        host_basic_info_data_t hardware = {0};
        mach_msg_type_number_t count = HOST_BASIC_INFO_COUNT;
        BOOL hasHardware = host_info(host, HOST_BASIC_INFO, (host_info_t)&hardware, &count) == KERN_SUCCESS;
        id cores = hasHardware && hardware.physical_cpu > 0 ? @(hardware.physical_cpu) : NSNull.null;
        NSDictionary *cpu = cpuSample(host);
        NSDictionary *sample = @{
            @"cpu": cpu[@"percent"] ?: NSNull.null,
            @"coreUsage": cpu[@"cores"] ?: @[],
            @"cpuTiers": cpu[@"tiers"] ?: @[],
            @"cpuCores": cores,
            @"memory": memoryUsage(host, hasHardware ? hardware.max_mem : 0),
            @"power": powerUsage()
        };
        mach_port_deallocate(mach_task_self(), host);
        NSData *json = [NSJSONSerialization dataWithJSONObject:sample options:NSJSONWritingSortedKeys error:NULL];
        if (!json) return 1;
        if (fwrite(json.bytes, 1, json.length, stdout) != json.length) return 1;
        putchar('\n');
    }
    return 0;
}
