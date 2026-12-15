# First file: provider, versioned name, ELF type and size from readelf.
# Second file: the hook's reviewed imports.  Weak references are optional.
FILENAME == ARGV[1] {
    if ($3 == "FUNC" || $3 == "IFUNC") callable[$1, $2] = 1
    if ($3 == "OBJECT" && $4 == 4) word[$1, $2] = 1
    next
}
!/^WEAK/ { need[$1, $2] = 1 }
END {
    need["libasound.so.2", "snd_pcm_open@ALSA_0.9"] = 1
    need["libasound.so.2", "_snd_pcm_plug_open@ALSA_0.9"] = 1
    for (key in need) {
        split(key, part, SUBSEP)
        if (part[2] ~ /^__stack_chk_guard@/ ? word[key] : callable[key]) continue
        print "Missing runtime export:", part[1], part[2]
        failed = 1
    }
    exit failed
}
