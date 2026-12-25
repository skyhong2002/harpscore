    // A second, immutable table uses the same take, sample rate, cursor,
    // tuning and loop as each normal voice. No new file I/O on note-on.
    decltype(sounds) pairs{};
    void* pairMap=nullptr;
    size_t pairLength=0;

    bool loadPairs(const std::wstring& file){
        if(pairMap!=nullptr)return true;
        Engine table;
        if(!table.load(file,21,medium,hard,gain))return false;
        for(int j=0;j<3;++j)for(int key=0;key<128;++key)for(int t=0;t<4;++t){
            const auto& s=sounds[j][key][t];
            const auto& p=table.sounds[j][key][t];
            if(bool(s.wave)!=(key>=40 && key<=84) || bool(p.wave)!=(key>=52 && key<=72))return false;
            if(p.wave && (p.root!=s.root || p.rate!=s.rate || p.begin!=s.begin ||
                    p.end!=s.end || p.size!=s.size || p.releaseUs!=s.releaseUs))return false;
        }
        pairs=table.sounds;
        pairMap=table.mapping;
        pairLength=table.length;
        table.mapping=nullptr;
        return true;
    }
    void resolvePair(){
        // Every simultaneous new note is a separate slot, even when the
        // host delivers both unisons on the same channel. Only this attack
        // participates. Earlier held notes and tails do not affect routing.
        std::array<Voice*,8> members{};
        int n=0;
        for(auto& v:voices)if(v.sample && v.born==clock && !v.ending){
            if(n>=8)return;
            int i=n++;
            while(i>0 && members[i-1]->key>v.key){
                members[i]=members[i-1];--i;
            }
            members[i]=&v;
        }
        if(n!=8 || members[3]->key!=members[4]->key)return;
        for(int i=0;i<4;++i){
            if(i<3 && members[i]->key>=members[i+1]->key)return;
            if(members[i]->key+12!=members[i+4]->key)return;
        }
        // A note in another octave, a minor-seventh voicing without a
        // shared pitch, a partial chord or a repeated standalone key keeps
        // its normal bank. All other slots retain their original samples.
        for(int i=3;i<=4;++i){
            Voice& v=*members[i];
            const auto& chosen=pairs[layer(std::max(1,int(std::round(v.groupVel*127.f))))][v.key][v.slotTake];
            if(chosen.wave)v.sample=&chosen;
        }
    }
