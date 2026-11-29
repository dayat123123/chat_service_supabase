package imaging

import (
	"encoding/binary"
	"fmt"
)

type riffChunk struct {
	id   string
	data []byte
}

func riffChunks(data []byte) ([]riffChunk, error) {
	var chunks []riffChunk
	for pos := 0; pos < len(data); {
		if pos+8 > len(data) {
			return nil, fmt.Errorf("%w: webp chunk header", ErrInvalid)
		}
		size := int(binary.LittleEndian.Uint32(data[pos+4:]))
		end := pos + 8 + size
		if size < 0 || end > len(data) || end < pos {
			return nil, fmt.Errorf("%w: webp chunk size", ErrInvalid)
		}
		chunks = append(chunks, riffChunk{id: string(data[pos : pos+4]), data: data[pos+8 : end]})
		pos = end + size&1
	}
	return chunks, nil
}

func firstWebPFrame(data []byte) ([]byte, error) {
	if len(data) < 12 {
		return nil, fmt.Errorf("%w: webp header", ErrInvalid)
	}
	size := int(binary.LittleEndian.Uint32(data[4:]))
	body := data[12:]
	if size >= 4 && size-4 < len(body) {
		body = body[:size-4]
	}
	chunks, err := riffChunks(body)
	if err != nil {
		return nil, err
	}
	if len(chunks) == 0 || chunks[0].id != "VP8X" || len(chunks[0].data) < 10 || chunks[0].data[0]&0x02 == 0 {
		return data, nil
	}
	var first []byte
	for _, c := range chunks {
		if c.id == "ANMF" {
			first = c.data
			break
		}
	}
	if len(first) < 16 {
		return nil, fmt.Errorf("%w: webp animation without frames", ErrInvalid)
	}
	w := 1 + int(uint32(first[6])|uint32(first[7])<<8|uint32(first[8])<<16)
	h := 1 + int(uint32(first[9])|uint32(first[10])<<8|uint32(first[11])<<16)
	if err := checkSize(w, h); err != nil {
		return nil, err
	}
	sub, err := riffChunks(first[16:])
	if err != nil {
		return nil, err
	}
	var alpha, bitstream *riffChunk
	for i := range sub {
		switch sub[i].id {
		case "ALPH":
			if alpha == nil {
				alpha = &sub[i]
			}
		case "VP8 ", "VP8L":
			if bitstream == nil {
				bitstream = &sub[i]
			}
		}
	}
	if bitstream == nil {
		return nil, fmt.Errorf("%w: webp frame without bitstream", ErrInvalid)
	}
	var out []riffChunk
	if alpha != nil && bitstream.id == "VP8 " {
		header := make([]byte, 10)
		header[0] = 0x10
		putUint24(header[4:], uint32(w-1))
		putUint24(header[7:], uint32(h-1))
		out = append(out, riffChunk{id: "VP8X", data: header}, *alpha)
	}
	out = append(out, *bitstream)
	return buildRIFF(out), nil
}

func putUint24(b []byte, v uint32) {
	b[0], b[1], b[2] = byte(v), byte(v>>8), byte(v>>16)
}

func buildRIFF(chunks []riffChunk) []byte {
	out := []byte("RIFF\x00\x00\x00\x00WEBP")
	for _, c := range chunks {
		out = append(out, c.id...)
		out = binary.LittleEndian.AppendUint32(out, uint32(len(c.data)))
		out = append(out, c.data...)
		if len(c.data)%2 == 1 {
			out = append(out, 0)
		}
	}
	binary.LittleEndian.PutUint32(out[4:], uint32(len(out)-8))
	return out
}
