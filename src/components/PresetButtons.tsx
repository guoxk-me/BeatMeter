import React from 'react';
import { View, Text, StyleSheet, Pressable } from 'react-native';
import { colors, tempoPresets } from '../constants';

interface PresetButtonsProps {
  currentBpm: number;
  onSelectPreset: (bpm: number) => void;
}

export const PresetButtons: React.FC<PresetButtonsProps> = ({
  currentBpm,
  onSelectPreset,
}) => {
  return (
    <View style={styles.container}>
      <View style={styles.grid}>
        {tempoPresets.map((bpm) => {
          const isActive = currentBpm === bpm;
          return (
            <Pressable
              key={bpm}
              style={({ pressed }) => [
                styles.button,
                isActive && styles.buttonActive,
                pressed && styles.buttonPressed,
              ]}
              onPress={() => onSelectPreset(bpm)}
            >
              {/* Active left accent bar */}
              {isActive && <View style={styles.activeBar} />}

              <Text style={[styles.bpmValue, isActive && styles.bpmValueActive]}>
                {bpm} BPM
              </Text>
            </Pressable>
          );
        })}
      </View>
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    paddingHorizontal: 24,
    paddingVertical: 6,
  },

  grid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: 10,
  },

  button: {
    width: '47.5%',
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.surface,
    borderRadius: 10,
    borderWidth: 1,
    borderColor: 'transparent',
    paddingVertical: 11,
    paddingHorizontal: 14,
    overflow: 'hidden',
    position: 'relative',
  },

  buttonActive: {
    backgroundColor: colors.primarySubtle,
    borderColor: 'transparent',
  },

  buttonPressed: {
    backgroundColor: colors.surfacePressed,
  },

  activeBar: {
    position: 'absolute',
    left: 0,
    top: 0,
    bottom: 0,
    width: 3,
    backgroundColor: colors.primary,
    borderTopLeftRadius: 10,
    borderBottomLeftRadius: 10,
  },

  bpmValue: {
    fontSize: 20,
    fontWeight: '700' as const,
    color: colors.textMuted,
  },

  bpmValueActive: {
    color: colors.primary,
  },
});
